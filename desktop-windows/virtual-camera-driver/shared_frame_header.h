#pragma once
#include <cstdint>

// Contrato binario compartido entre el backend Rust de StreamCam Studio
// y el filtro nativo Windows DirectShow / Media Foundation Virtual Camera.
// Nombre del objeto de memoria compartida: L"Local\\StreamCamStudio_VirtualCam_FrameBuf"

constexpr uint32_t STREAMCAM_SHM_MAGIC = 0x5343414Du; // 'SCAM'
constexpr uint32_t STREAMCAM_SHM_VERSION = 1u;
constexpr uint32_t STREAMCAM_PIXFMT_RGBA8888 = 1u;

#pragma pack(push, 1)
struct StreamCamSharedFrameHeader {
    uint32_t magic;
    uint32_t version;
    uint64_t frame_seq;
    uint32_t width;
    uint32_t height;
    uint32_t pixel_format;
    uint32_t watermark_active;
    uint64_t timestamp_us;
    uint32_t payload_bytes;
    uint32_t reserved[6];
};
#pragma pack(pop)

static_assert(sizeof(StreamCamSharedFrameHeader) == 64, "Header must be exactly 64 bytes");
