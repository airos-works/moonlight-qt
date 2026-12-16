#include "haikuvaapi.h"
#include "utils.h"

#include <QFile>

extern "C" {
#include <libavutil/hwcontext_vaapi.h>
}

HaikuVaapiRenderer::HaikuVaapiRenderer()
    : IFFmpegRenderer(RendererType::VAAPI),
      m_HwContext(nullptr)
{
}

HaikuVaapiRenderer::~HaikuVaapiRenderer()
{
    if (m_HwContext != nullptr) {
        av_buffer_unref(&m_HwContext);
    }
}

bool HaikuVaapiRenderer::initialize(PDECODER_PARAMETERS)
{
    // The GPU user land (and its VA drivers) is only set up where an
    // accelerated DRM driver runs the GPU. Elsewhere there is no render node.
    QByteArray device = qgetenv("MOONLIGHT_VAAPI_DEVICE");
    if (device.isEmpty()) {
        device = "/dev/dri/renderD128";
    }
    if (!QFile::exists(QString::fromUtf8(device))) {
        SDL_LogInfo(SDL_LOG_CATEGORY_APPLICATION,
                    "VA-API: no render node at %s",
                    device.constData());
        m_InitFailureReason = InitFailureReason::NoHardwareSupport;
        return false;
    }

    int err = av_hwdevice_ctx_create(&m_HwContext, AV_HWDEVICE_TYPE_VAAPI,
                                     device.constData(), nullptr, 0);
    if (err != 0) {
        char errbuf[AV_ERROR_MAX_STRING_SIZE];
        av_strerror(err, errbuf, sizeof(errbuf));
        SDL_LogWarn(SDL_LOG_CATEGORY_APPLICATION,
                    "VA-API: av_hwdevice_ctx_create(%s) failed: %s",
                    device.constData(), errbuf);
        m_InitFailureReason = InitFailureReason::NoHardwareSupport;
        return false;
    }

    auto deviceContext = (AVHWDeviceContext*)m_HwContext->data;
    auto vaDeviceContext = (AVVAAPIDeviceContext*)deviceContext->hwctx;
    const char* vendor = vaQueryVendorString(vaDeviceContext->display);
    SDL_LogInfo(SDL_LOG_CATEGORY_APPLICATION,
                "VA-API driver: %s",
                vendor ? vendor : "<unknown>");
    return true;
}

bool HaikuVaapiRenderer::prepareDecoderContext(AVCodecContext* context, AVDictionary**)
{
    context->hw_device_ctx = av_buffer_ref(m_HwContext);

    SDL_LogInfo(SDL_LOG_CATEGORY_APPLICATION,
                "Using VA-API accelerated decoder with read-back");
    return true;
}

void HaikuVaapiRenderer::renderFrame(AVFrame*)
{
    // The frontend renderer (SDL) draws the frames it reads back
    SDL_assert(false);
}

bool HaikuVaapiRenderer::isDirectRenderingSupported()
{
    return false;
}

int HaikuVaapiRenderer::getDecoderCapabilities()
{
    int caps;
    if (!Utils::getEnvironmentVariableOverride("VAAPI_CAPS", &caps)) {
        // As VAAPIRenderer: VA-API decoders handle reference frame
        // invalidation for HEVC and AV1
        caps = CAPABILITY_REFERENCE_FRAME_INVALIDATION_HEVC |
               CAPABILITY_REFERENCE_FRAME_INVALIDATION_AV1;
    }
    return caps;
}
