#include <AudioToolbox/AudioToolbox.h>

#include "audio/output/speaker/speaker.h"

#define FRAMES_MAX 4096

static OSStatus fill(__unused void *context,
    __unused AudioUnitRenderActionFlags *flags,
    __unused const AudioTimeStamp *time, __unused UInt32 bus, UInt32 frames,
    AudioBufferList *buffers)
{
    speaker_fill(buffers->mBuffers[0].mData, frames);
    return noErr;
}

static bool set(AudioUnit unit, AudioUnitPropertyID property,
    AudioUnitScope scope, const void *value, uint32_t size)
{
    return AudioUnitSetProperty(unit, property, scope, 0, value, size)
        == noErr;
}

static bool start(AudioUnit unit)
{
    AudioStreamBasicDescription format = {
        .mSampleRate = SPEAKER_RATE,
        .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked,
        .mBytesPerPacket = 2 * sizeof(float),
        .mFramesPerPacket = 1,
        .mBytesPerFrame = 2 * sizeof(float),
        .mChannelsPerFrame = 2,
        .mBitsPerChannel = 32,
    };
    AURenderCallbackStruct callback = {fill, NULL};
    UInt32 limit = FRAMES_MAX;
    UInt32 frames = TICK;
    set(unit, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global,
        &frames, sizeof(frames));
    return set(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input,
               &format, sizeof(format))
        && set(unit, kAudioUnitProperty_MaximumFramesPerSlice,
            kAudioUnitScope_Global, &limit, sizeof(limit))
        && set(unit, kAudioUnitProperty_SetRenderCallback,
            kAudioUnitScope_Input, &callback, sizeof(callback))
        && AudioUnitInitialize(unit) == noErr
        && AudioOutputUnitStart(unit) == noErr;
}

void speaker_open_device(void)
{
    AudioComponentDescription description = {
        .componentType = kAudioUnitType_Output,
        .componentSubType = kAudioUnitSubType_DefaultOutput,
        .componentManufacturer = kAudioUnitManufacturer_Apple,
    };
    AudioComponent component = AudioComponentFindNext(NULL, &description);
    AudioUnit unit;
    if (component && AudioComponentInstanceNew(component, &unit) == noErr
        && !start(unit)) {
        AudioComponentInstanceDispose(unit);
    }
}
