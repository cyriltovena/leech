#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <sys/attr.h>
#include <sys/stat.h>
#include <unistd.h>

// Return non-shared bytes of fd on APFS (ATTR_CMNEXT_PRIVATESIZE), or -1 if unavailable.
int64_t leech_private_size(int32_t fd) {
    struct attrlist al = {
        .bitmapcount = ATTR_BIT_MAP_COUNT,
        .commonattr = ATTR_CMN_RETURNED_ATTRS,
        .forkattr = ATTR_CMNEXT_PRIVATESIZE,
    };
    struct __attribute__((packed)) {
        uint32_t length;
        attribute_set_t returned;
        int64_t private_size;
    } out = {0};
    if (fgetattrlist(fd, &al, &out, sizeof(out), FSOPT_ATTR_CMN_EXTENDED) != 0) return -1;
    if ((out.returned.forkattr & ATTR_CMNEXT_PRIVATESIZE) == 0 || out.private_size < 0) return -1;
    return out.private_size;
}

// Read up to max_pairs block-aligned physical [start, end) byte ranges for fd starting at *io_offset.
// Returns the number of pairs written (>= 0; 0 means done), or -1 on error/unsupported.
int32_t leech_next_extents(
    int32_t fd,
    int64_t file_size,
    int64_t *io_offset,
    uint64_t *out_pairs,
    uint32_t max_pairs
) {
    if (!io_offset || !out_pairs || max_pairs == 0 || file_size <= 0) return 0;
    struct stat st;
    if (fstat(fd, &st) != 0) return -1;
    uint64_t blk = (st.st_blksize > 0 && st.st_blksize <= 65536 &&
                    (st.st_blksize & (st.st_blksize - 1)) == 0)
        ? (uint64_t)st.st_blksize
        : 4096ULL;
    off_t off = (off_t)(*io_offset);
    if (off < 0) return -1;
    uint32_t count = 0;
    // Cap each F_LOG2PHYS_EXT query at 1 GiB to avoid 32-bit blockmap limits on large VM images.
    const off_t max_step = 1LL << 30;
    while (off < (off_t)file_size) {
        off_t remain = (off_t)file_size - off;
        if (remain > max_step) remain = max_step;
        struct log2phys l2p = {
            .l2p_flags = 0,
            .l2p_contigbytes = remain,
            .l2p_devoffset = off,
        };
        if (fcntl(fd, F_LOG2PHYS_EXT, &l2p) != 0) {
            if (errno == ERANGE) {
                off = (off_t)file_size;
                break;
            }
            return -1;
        }
        if (l2p.l2p_contigbytes <= 0) return -1;
        if (l2p.l2p_devoffset <= 0) {
            // Sparse hole: jump to the next data region when SEEK_DATA is supported.
            off_t next_off = off + l2p.l2p_contigbytes;
#ifdef SEEK_DATA
            off_t data_off = lseek(fd, next_off, SEEK_DATA);
            if (data_off < 0) {
                if (errno == ENXIO) {
                    off = (off_t)file_size;
                    break;
                }
            } else if (data_off > next_off) {
                next_off = data_off;
            }
#endif
            off = next_off;
            continue;
        }
        uint64_t raw_start = (uint64_t)l2p.l2p_devoffset;
        uint64_t raw_len = (uint64_t)l2p.l2p_contigbytes;
        uint64_t mask = blk - 1;
        if (raw_start > UINT64_MAX - mask || raw_len > UINT64_MAX - mask - raw_start) return -1;
        uint64_t start = raw_start & ~mask;
        uint64_t end = (raw_start + raw_len + mask) & ~mask;
        if (end <= start) return -1;
        if (count > 0 && out_pairs[(size_t)(count - 1) * 2 + 1] == start) {
            out_pairs[(size_t)(count - 1) * 2 + 1] = end;
            off += l2p.l2p_contigbytes;
            continue;
        }
        if (count == max_pairs) break;
        out_pairs[(size_t)count * 2] = start;
        out_pairs[(size_t)count * 2 + 1] = end;
        count++;
        off += l2p.l2p_contigbytes;
    }
    *io_offset = (int64_t)off;
    return (int32_t)count;
}
