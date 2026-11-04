// Performance: render on the GPU (was software-only, which made animations choppy)
user_pref("layers.acceleration.disabled", false);
user_pref("gfx.webrender.all", true);
user_pref("gfx.webrender.software", false);
// Hardware video decoding on the AMD GPU
user_pref("media.ffmpeg.vaapi.enabled", true);
user_pref("media.hardware-video-decoding.enabled", true);
