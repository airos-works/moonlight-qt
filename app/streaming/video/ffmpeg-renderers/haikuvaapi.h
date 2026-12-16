#pragma once

#include "renderer.h"

// air/OS (Haiku): hardware decoding through FFmpeg's VA-API hwaccel, on the
// libva of the air/OS GPU user land and the VA driver of the GPU (radeonsi
// on amdgpu_drm, iHD or i965 on i915_drm, nouveau). The decoded surfaces are
// read back for the SDL renderer to draw: Haiku's SDL windows have no EGL
// surfaces to import them into.
class HaikuVaapiRenderer : public IFFmpegRenderer
{
public:
    HaikuVaapiRenderer();
    virtual ~HaikuVaapiRenderer() override;
    virtual bool initialize(PDECODER_PARAMETERS params) override;
    virtual bool prepareDecoderContext(AVCodecContext* context, AVDictionary** options) override;
    virtual void renderFrame(AVFrame* frame) override;
    virtual bool isDirectRenderingSupported() override;
    virtual int getDecoderCapabilities() override;

private:
    AVBufferRef* m_HwContext;
};
