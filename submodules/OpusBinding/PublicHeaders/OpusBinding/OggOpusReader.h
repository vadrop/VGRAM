#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface OggOpusFrame : NSObject

@property (nonatomic, readonly) int numSamples;
@property (nonatomic, strong, readonly) NSData *data;

@end

@interface OggOpusReader : NSObject

- (instancetype _Nullable)initWithPath:(NSString *)path;

- (int32_t)read:(void *)pcmData bufSize:(int)bufSize;

/// Reads interleaved stereo PCM. bufSize counts Int16 values across both channels.
/// Returns frames per channel, zero at EOF, or a negative Opus error code.
- (int32_t)readStereo:(void *)pcmData bufSize:(int)bufSize;

+ (NSArray<OggOpusFrame *> * _Nullable)extractFrames:(NSData *)data;

@end

NS_ASSUME_NONNULL_END
