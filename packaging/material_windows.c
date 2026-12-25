// The upstream Blood UI has no custom Direct3D shaders. tools/windows.ps1 patches them into the
// release build. In a plain `blood build` or `blood test` the linker uses this function instead:
// no shader registers, and the map draws flat tiles.
#include <stdint.h>

uint32_t leech_no_material(uint64_t host, uint32_t slot, const char *source, uint64_t source_len, const char *entry, uint64_t entry_len) {
    (void)host; (void)slot; (void)source; (void)source_len; (void)entry; (void)entry_len;
    return 0;
}
#pragma comment(linker, "/alternatename:blood_win_register_material=leech_no_material")
