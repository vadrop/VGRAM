#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One recognised word with its start time in seconds.
@interface VGWhisperWord : NSObject

@property (nonatomic, strong, readonly) NSString *text;
@property (nonatomic, readonly) double time;

- (instancetype)initWithText:(NSString *)text time:(double)time;

@end

/// One recognised phrase (a line of the song).
@interface VGWhisperSegment : NSObject

@property (nonatomic, readonly) double start;
@property (nonatomic, readonly) double end;
@property (nonatomic, strong, readonly) NSString *text;
@property (nonatomic, strong, readonly) NSArray<VGWhisperWord *> *words;

- (instancetype)initWithStart:(double)start end:(double)end text:(NSString *)text words:(NSArray<VGWhisperWord *> *)words;

@end

/// Speech recognition with a whisper model file on the phone. Not thread safe: use one at a time, off the main thread.
@interface VGWhisper : NSObject

/// Loads the model; nil when the file can't be read.
- (nullable instancetype)initWithModelPath:(NSString *)path;

/// Recognises 16 kHz mono samples. `language` is a code like "ru" or "auto". `segment` is called for every new
/// phrase as soon as it is ready; `progress` with 0...100. Returns the detected language code, or nil on failure.
- (nullable NSString *)transcribeSamples:(const float *)samples count:(NSInteger)count language:(NSString *)language prompt:(nullable NSString *)prompt threads:(NSInteger)threads segment:(void (^)(VGWhisperSegment *segment))segment progress:(void (^)(NSInteger progress))progress;

/// Stops a running recognition as soon as possible.
- (void)cancel;

@end

NS_ASSUME_NONNULL_END
