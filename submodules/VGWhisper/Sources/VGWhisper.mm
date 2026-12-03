#import <VGWhisper/VGWhisper.h>

#include <atomic>
#include <string>
#include <vector>
#include "whisper.h"

@implementation VGWhisperWord

- (instancetype)initWithText:(NSString *)text time:(double)time {
    self = [super init];
    if (self != nil) {
        _text = text;
        _time = time;
    }
    return self;
}

@end

@implementation VGWhisperSegment

- (instancetype)initWithStart:(double)start end:(double)end text:(NSString *)text words:(NSArray<VGWhisperWord *> *)words {
    self = [super init];
    if (self != nil) {
        _start = start;
        _end = end;
        _text = text;
        _words = words;
    }
    return self;
}

@end

namespace {

struct VGWhisperRun {
    struct whisper_context *context = nullptr;
    void (^segment)(VGWhisperSegment *) = nil;
    void (^progress)(NSInteger) = nil;
    std::atomic<bool> *cancelled = nullptr;
};

static NSString *VGWhisperString(const std::string &bytes) {
    NSString *string = [[NSString alloc] initWithBytes:bytes.data() length:bytes.size() encoding:NSUTF8StringEncoding];
    if (string == nil) {
        // A word cut in the middle of a letter: keep what can be read
        NSData *data = [NSData dataWithBytes:bytes.data() length:bytes.size()];
        string = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if (string == nil) {
            std::string trimmed = bytes;
            while (!trimmed.empty() && string == nil) {
                trimmed.pop_back();
                string = [[NSString alloc] initWithBytes:trimmed.data() length:trimmed.size() encoding:NSUTF8StringEncoding];
            }
        }
    }
    return [(string ?: @"") stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static void VGWhisperNewSegment(struct whisper_context *context, struct whisper_state *state, int newCount, void *userData) {
    VGWhisperRun *run = (VGWhisperRun *)userData;
    if (run == nullptr || run->segment == nil) {
        return;
    }
    const int total = whisper_full_n_segments(context);
    const whisper_token eot = whisper_token_eot(context);
    for (int i = MAX(0, total - newCount); i < total; i++) {
        const double start = (double)whisper_full_get_segment_t0(context, i) / 100.0;
        const double end = (double)whisper_full_get_segment_t1(context, i) / 100.0;
        NSMutableArray<VGWhisperWord *> *words = [[NSMutableArray alloc] init];
        std::string current;
        double currentTime = start;
        const int tokenCount = whisper_full_n_tokens(context, i);
        for (int j = 0; j < tokenCount; j++) {
            whisper_token_data data = whisper_full_get_token_data(context, i, j);
            if (data.id >= eot) {
                continue;
            }
            const char *piece = whisper_full_get_token_text(context, i, j);
            if (piece == nullptr) {
                continue;
            }
            std::string text(piece);
            if (!text.empty() && text[0] == ' ' && !current.empty()) {
                NSString *word = VGWhisperString(current);
                if (word.length != 0) {
                    [words addObject:[[VGWhisperWord alloc] initWithText:word time:currentTime]];
                }
                current.clear();
            }
            if (current.empty()) {
                currentTime = data.t0 >= 0 ? MAX(start, (double)data.t0 / 100.0) : start;
            }
            current += text;
        }
        if (!current.empty()) {
            NSString *word = VGWhisperString(current);
            if (word.length != 0) {
                [words addObject:[[VGWhisperWord alloc] initWithText:word time:currentTime]];
            }
        }
        const char *segmentText = whisper_full_get_segment_text(context, i);
        NSString *text = VGWhisperString(std::string(segmentText ?: ""));
        if (text.length == 0) {
            continue;
        }
        run->segment([[VGWhisperSegment alloc] initWithStart:start end:end text:text words:words]);
    }
}

static void VGWhisperProgress(struct whisper_context *context, struct whisper_state *state, int progress, void *userData) {
    VGWhisperRun *run = (VGWhisperRun *)userData;
    if (run != nullptr && run->progress != nil) {
        run->progress(progress);
    }
}

static bool VGWhisperAbort(void *userData) {
    VGWhisperRun *run = (VGWhisperRun *)userData;
    return run != nullptr && run->cancelled != nullptr && run->cancelled->load();
}

static bool VGWhisperEncoderBegin(struct whisper_context *context, struct whisper_state *state, void *userData) {
    VGWhisperRun *run = (VGWhisperRun *)userData;
    return !(run != nullptr && run->cancelled != nullptr && run->cancelled->load());
}

}

@interface VGWhisper () {
    struct whisper_context *_context;
    std::atomic<bool> _cancelled;
}

@end

@implementation VGWhisper

- (nullable instancetype)initWithModelPath:(NSString *)path {
    self = [super init];
    if (self != nil) {
        _cancelled = false;
        struct whisper_context_params params = whisper_context_default_params();
        params.use_gpu = false;
        _context = whisper_init_from_file_with_params(path.fileSystemRepresentation, params);
        if (_context == nullptr) {
            return nil;
        }
    }
    return self;
}

- (void)dealloc {
    if (_context != nullptr) {
        whisper_free(_context);
        _context = nullptr;
    }
}

- (void)cancel {
    _cancelled = true;
}

- (nullable NSString *)transcribeSamples:(const float *)samples count:(NSInteger)count language:(NSString *)language prompt:(nullable NSString *)prompt threads:(NSInteger)threads segment:(void (^)(VGWhisperSegment *segment))segment progress:(void (^)(NSInteger progress))progress {
    if (_context == nullptr || samples == nullptr || count <= 0) {
        return nil;
    }
    _cancelled = false;
    VGWhisperRun run;
    run.context = _context;
    run.segment = segment;
    run.progress = progress;
    run.cancelled = &_cancelled;

    std::string languageValue = language.length != 0 ? std::string(language.UTF8String) : std::string("auto");
    // VGRAM: "ruen" — songs are only Russian or English (item 219): the language is heard on a piece from the middle of
    // the song (where the singing usually is) and only those two are compared
    if (languageValue == "ruen") {
        languageValue = "ru";
        const NSInteger window = 30 * 16000;
        NSInteger offset = count > window ? MIN(count / 3, count - window) : 0;
        NSInteger length = MIN(window, count - offset);
        if (length > 16000 && whisper_pcm_to_mel(_context, samples + offset, (int)length, (int)MAX(1, threads)) == 0) {
            std::vector<float> probs((size_t)whisper_lang_max_id() + 1, 0.0f);
            if (whisper_lang_auto_detect(_context, 0, (int)MAX(1, threads), probs.data()) >= 0) {
                const int ru = whisper_lang_id("ru");
                const int en = whisper_lang_id("en");
                if (ru >= 0 && en >= 0 && probs[(size_t)en] > probs[(size_t)ru]) {
                    languageValue = "en";
                }
            }
        }
    }
    std::string promptValue = prompt.length != 0 ? std::string(prompt.UTF8String) : std::string();

    struct whisper_full_params params = whisper_full_default_params(WHISPER_SAMPLING_BEAM_SEARCH);
    params.n_threads = (int)MAX(1, threads);
    params.print_progress = false;
    params.print_realtime = false;
    params.print_special = false;
    params.print_timestamps = false;
    params.translate = false;
    params.no_context = true;
    params.token_timestamps = true;
    params.suppress_blank = true;
    params.suppress_non_speech_tokens = true;
    params.language = languageValue.c_str();
    params.detect_language = false;
    params.beam_search.beam_size = 3;
    params.greedy.best_of = 3;
    params.entropy_thold = 2.4f;
    params.logprob_thold = -1.0f;
    params.initial_prompt = promptValue.empty() ? nullptr : promptValue.c_str();
    params.new_segment_callback = VGWhisperNewSegment;
    params.new_segment_callback_user_data = &run;
    params.progress_callback = VGWhisperProgress;
    params.progress_callback_user_data = &run;
    params.abort_callback = VGWhisperAbort;
    params.abort_callback_user_data = &run;
    params.encoder_begin_callback = VGWhisperEncoderBegin;
    params.encoder_begin_callback_user_data = &run;

    const int result = whisper_full(_context, params, samples, (int)count);
    if (result != 0 || _cancelled.load()) {
        return nil;
    }
    const int languageId = whisper_full_lang_id(_context);
    const char *code = languageId >= 0 ? whisper_lang_str(languageId) : nullptr;
    return code != nullptr ? [NSString stringWithUTF8String:code] : @"";
}

@end
