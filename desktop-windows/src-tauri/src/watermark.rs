use image::RgbaImage;

/// Dibuja una marca de agua discreta y semitransparente ("STREAMCAM STUDIO")
/// en la esquina inferior derecha de un frame RGBA para la salida de cámara virtual
/// cuando la suscripción Pro (USD 20/año) no está activa.
pub fn apply_subtle_watermark(img: &mut RgbaImage) {
    let (w, h) = img.dimensions();
    if w < 240 || h < 120 {
        return;
    }

    let text = "STREAMCAM STUDIO";
    let scale = if w >= 3200 {
        3u32
    } else if w >= 1600 {
        2u32
    } else {
        1u32
    };

    let glyph_w = 5 * scale;
    let glyph_h = 7 * scale;
    let spacing = 2 * scale;
    let text_w = (text.len() as u32) * (glyph_w + spacing) - spacing;

    let pad_x = 12 * scale;
    let pad_y = 7 * scale;
    let dot_size = 6 * scale;
    let dot_gap = 7 * scale;

    let pill_w = pad_x * 2 + dot_size + dot_gap + text_w;
    let pill_h = pad_y * 2 + glyph_h;
    let margin = 16 * scale;

    if pill_w + margin * 2 >= w || pill_h + margin * 2 >= h {
        return;
    }

    let start_x = w - margin - pill_w;
    let start_y = h - margin - pill_h;

    // 1. Fondo semitransparente oscuro (glass pill ~42% opacidad)
    for py in start_y..(start_y + pill_h) {
        for px in start_x..(start_x + pill_w) {
            blend_pixel(img, px, py, 11, 14, 20, 0.42);
        }
    }

    // 2. Borde sutil translúcido
    for px in start_x..(start_x + pill_w) {
        blend_pixel(img, px, start_y, 255, 255, 255, 0.14);
        blend_pixel(img, px, start_y + pill_h - 1, 255, 255, 255, 0.14);
    }
    for py in start_y..(start_y + pill_h) {
        blend_pixel(img, start_x, py, 255, 255, 255, 0.14);
        blend_pixel(img, start_x + pill_w - 1, py, 255, 255, 255, 0.14);
    }

    // 3. Punto indicador cian semitransparente
    let dot_x = start_x + pad_x;
    let dot_y = start_y + (pill_h - dot_size) / 2;
    for dy in 0..dot_size {
        for dx in 0..dot_size {
            blend_pixel(img, dot_x + dx, dot_y + dy, 56, 189, 248, 0.65);
        }
    }

    // 4. Texto "STREAMCAM STUDIO" blanco semitransparente (~52% opacidad)
    let mut cursor_x = dot_x + dot_size + dot_gap;
    let text_y = start_y + pad_y;
    for ch in text.chars() {
        let bitmap = glyph_5x7(ch);
        for (row, bits) in bitmap.iter().enumerate() {
            for col in 0..5u32 {
                if (bits & (1 << (4 - col))) != 0 {
                    for sy in 0..scale {
                        for sx in 0..scale {
                            blend_pixel(
                                img,
                                cursor_x + col * scale + sx,
                                text_y + (row as u32) * scale + sy,
                                241,
                                245,
                                249,
                                0.52,
                            );
                        }
                    }
                }
            }
        }
        cursor_x += glyph_w + spacing;
    }
}

#[inline]
fn blend_pixel(img: &mut RgbaImage, x: u32, y: u32, r: u8, g: u8, b: u8, alpha: f32) {
    let px = img.get_pixel_mut(x, y);
    let inv = 1.0 - alpha;
    px[0] = (px[0] as f32 * inv + r as f32 * alpha) as u8;
    px[1] = (px[1] as f32 * inv + g as f32 * alpha) as u8;
    px[2] = (px[2] as f32 * inv + b as f32 * alpha) as u8;
    px[3] = 255;
}

fn glyph_5x7(ch: char) -> [u8; 7] {
    match ch {
        'A' => [0b01110, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001],
        'C' => [0b01110, 0b10001, 0b10000, 0b10000, 0b10000, 0b10001, 0b01110],
        'D' => [0b11110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b11110],
        'E' => [0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b11111],
        'I' => [0b01110, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        'M' => [0b10001, 0b11011, 0b10101, 0b10101, 0b10001, 0b10001, 0b10001],
        'O' => [0b01110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110],
        'R' => [0b11110, 0b10001, 0b10001, 0b11110, 0b10100, 0b10010, 0b10001],
        'S' => [0b01111, 0b10000, 0b10000, 0b01110, 0b00001, 0b00001, 0b11110],
        'T' => [0b11111, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100],
        'U' => [0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110],
        _ => [0; 7],
    }
}
