/*
 * Fast streaming zstd decompressor for raw target image installation.
 *
 * Reads stdin in 4 MiB chunks and writes stdout in large blocks so block
 * devices and ISO/squashfs backends are not driven through stdio's small
 * default buffers. Uses libzstd's streaming API and supports concatenated
 * frames.
 */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <zstd.h>

#define IN_CAP (4u * 1024u * 1024u)
#define OUT_CAP (16u * 1024u * 1024u)

static int write_all(int fd, const unsigned char *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t n = write(fd, buf + off, len - off);
        if (n < 0) {
            if (errno == EINTR) continue;
            perror("fast-zstd: write");
            return -1;
        }
        if (n == 0) {
            fprintf(stderr, "fast-zstd: short write\n");
            return -1;
        }
        off += (size_t)n;
    }
    return 0;
}

int main(void) {
    ZSTD_DStream *ds = ZSTD_createDStream();
    if (!ds) {
        fprintf(stderr, "fast-zstd: cannot create decompressor\n");
        return 1;
    }
    size_t rc = ZSTD_initDStream(ds);
    if (ZSTD_isError(rc)) {
        fprintf(stderr, "fast-zstd: init failed: %s\n", ZSTD_getErrorName(rc));
        ZSTD_freeDStream(ds);
        return 1;
    }
    unsigned char *in = malloc(IN_CAP);
    unsigned char *out = malloc(OUT_CAP);
    if (!in || !out) {
        fprintf(stderr, "fast-zstd: out of memory\n");
        free(in);
        free(out);
        ZSTD_freeDStream(ds);
        return 1;
    }

    ZSTD_inBuffer zin = {in, 0, 0};
    ZSTD_outBuffer zout = {out, OUT_CAP, 0};
    size_t last = 1;
    int status = 0;
    for (;;) {
        if (zin.pos == zin.size) {
            ssize_t n;
            do {
                n = read(STDIN_FILENO, in, IN_CAP);
            } while (n < 0 && errno == EINTR);
            if (n < 0) {
                perror("fast-zstd: read");
                status = 1;
                break;
            }
            if (n == 0) {
                if (last != 0) {
                    fprintf(stderr, "fast-zstd: truncated input\n");
                    status = 1;
                }
                break;
            }
            zin.size = (size_t)n;
            zin.pos = 0;
        }
        while (zin.pos < zin.size) {
            if (zout.pos == zout.size) {
                if (write_all(STDOUT_FILENO, out, zout.pos) != 0) {
                    status = 1;
                    goto done;
                }
                zout.pos = 0;
            }
            size_t ret = ZSTD_decompressStream(ds, &zout, &zin);
            if (ZSTD_isError(ret)) {
                fprintf(stderr, "fast-zstd: %s\n", ZSTD_getErrorName(ret));
                status = 1;
                goto done;
            }
            last = ret;
        }
    }
done:
    if (status == 0 && zout.pos > 0) {
        if (write_all(STDOUT_FILENO, out, zout.pos) != 0) {
            status = 1;
        }
    }
    free(in);
    free(out);
    ZSTD_freeDStream(ds);
    return status;
}
