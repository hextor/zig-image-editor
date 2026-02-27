#ifndef ZIG_IMAGE_OPS_H
#define ZIG_IMAGE_OPS_H

#include <stddef.h>
#include <stdint.h>

int32_t zig_convert_bw(
    const char *input_path_z,
    const char *output_path_z,
    uint8_t *err_buf,
    size_t err_buf_len
);

int32_t zig_adjust_rgba(
    const char *input_path_z,
    const char *output_path_z,
    float red_gain,
    float green_gain,
    float blue_gain,
    float opacity,
    uint8_t *err_buf,
    size_t err_buf_len
);

int32_t zig_adjust_rgba_inplace(
    uint8_t *pixels_ptr,
    size_t pixels_len,
    float red_gain,
    float green_gain,
    float blue_gain,
    float opacity,
    uint8_t *err_buf,
    size_t err_buf_len
);

#endif
