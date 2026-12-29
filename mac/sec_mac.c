#define __STDC_WANT_LIB_EXT1__ 1
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static bool copy_c_path(const uint8_t *ptr, uint64_t len, char *out, size_t cap) {
    if (ptr == NULL || len == 0 || len >= cap) return false;
    if (memchr(ptr, 0, (size_t)len) != NULL) return false;
    memcpy(out, ptr, (size_t)len);
    out[len] = '\0';
    return true;
}

static void zero_mem(void *p, size_t n) {
    if (p == NULL || n == 0) return;
#if defined(__APPLE__)
    (void)memset_s(p, n, 0, n);
#else
    volatile uint8_t *vp = (volatile uint8_t *)p;
    for (size_t i = 0; i < n; i++) vp[i] = 0;
#endif
}

/* Creates a private 0700 directory (or verifies an existing non-symlink dir owned by getuid()). */
int32_t syncer_sec_ensure_private_dir(const uint8_t *path_ptr, uint64_t path_len) {
    char path[1024];
    if (!copy_c_path(path_ptr, path_len, path, sizeof(path))) return -1;

    if (mkdir(path, 0700) != 0 && errno != EEXIST) {
        return -1;
    }

    struct stat st;
    if (lstat(path, &st) != 0) return -1;
    if (!S_ISDIR(st.st_mode)) return -1;
    if (st.st_uid != getuid()) return -1;
    if ((st.st_mode & 0077) != 0) {
        if (chmod(path, 0700) != 0) return -1;
    }
    return 0;
}

/* Atomically creates a brand-new 0600 file (O_CREAT|O_EXCL|O_NOFOLLOW) and writes secret bytes. */
int32_t syncer_sec_write_secret_file(
    const uint8_t *path_ptr,
    uint64_t path_len,
    const uint8_t *data_ptr,
    uint64_t data_len
) {
    char path[1024];
    if (!copy_c_path(path_ptr, path_len, path, sizeof(path))) return -1;
    if (data_len > 4096) return -1;

    int fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
    if (fd < 0) return -1;

    uint64_t written = 0;
    while (written < data_len) {
        ssize_t n = write(fd, data_ptr + written, (size_t)(data_len - written));
        if (n < 0) {
            if (errno == EINTR) continue;
            close(fd);
            unlink(path);
            return -1;
        }
        written += (uint64_t)n;
    }
    close(fd);
    return 0;
}

/* Overwrites a regular non-symlink file with zeros and unlinks it. */
int32_t syncer_sec_wipe_and_unlink(const uint8_t *path_ptr, uint64_t path_len) {
    char path[1024];
    if (!copy_c_path(path_ptr, path_len, path, sizeof(path))) return -1;

    int fd = open(path, O_RDWR | O_NOFOLLOW);
    if (fd >= 0) {
        struct stat st;
        if (fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && st.st_uid == getuid() && st.st_size > 0 && st.st_size <= 65536) {
            uint8_t zeros[256];
            memset(zeros, 0, sizeof(zeros));
            off_t left = st.st_size;
            (void)lseek(fd, 0, SEEK_SET);
            while (left > 0) {
                size_t chunk = left > (off_t)sizeof(zeros) ? sizeof(zeros) : (size_t)left;
                ssize_t w = write(fd, zeros, chunk);
                if (w <= 0) break;
                left -= w;
            }
        }
        close(fd);
    }
    if (unlink(path) != 0 && errno != ENOENT) return -1;
    return 0;
}

/* Used exclusively in SSH_ASKPASS mode: verifies 0600 regular file owned by current UID,
 * emits its contents + newline to stdout, zeroes the file & stack buffer, and unlinks it. */
int32_t syncer_sec_emit_and_wipe_askpass(const uint8_t *path_ptr, uint64_t path_len) {
    char path[1024];
    if (!copy_c_path(path_ptr, path_len, path, sizeof(path))) return -1;

    int fd = open(path, O_RDWR | O_NOFOLLOW);
    if (fd < 0) return -1;

    struct stat st;
    if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_uid != getuid() || (st.st_mode & 0077) != 0) {
        close(fd);
        return -1;
    }
    if (st.st_size < 0 || st.st_size > 4096) {
        close(fd);
        return -1;
    }

    uint8_t buf[4098];
    size_t total = 0;
    size_t target = (size_t)st.st_size;
    while (total < target) {
        ssize_t r = read(fd, buf + total, target - total);
        if (r < 0) {
            if (errno == EINTR) continue;
            zero_mem(buf, sizeof(buf));
            close(fd);
            unlink(path);
            return -1;
        }
        if (r == 0) break;
        total += (size_t)r;
    }

    /* Immediately zero and unlink the secret file before writing to stdout. */
    uint8_t zeros[256];
    memset(zeros, 0, sizeof(zeros));
    (void)lseek(fd, 0, SEEK_SET);
    size_t left = total;
    while (left > 0) {
        size_t chunk = left > sizeof(zeros) ? sizeof(zeros) : left;
        ssize_t w = write(fd, zeros, chunk);
        if (w <= 0) break;
        left -= (size_t)w;
    }
    close(fd);
    unlink(path);

    buf[total] = '\n';
    size_t out_len = total + 1;
    size_t sent = 0;
    while (sent < out_len) {
        ssize_t w = write(STDOUT_FILENO, buf + sent, out_len - sent);
        if (w < 0) {
            if (errno == EINTR) continue;
            zero_mem(buf, sizeof(buf));
            return -1;
        }
        sent += (size_t)w;
    }
    zero_mem(buf, sizeof(buf));
    return 0;
}

int32_t syncer_sec_remove_empty_dir(const uint8_t *path_ptr, uint64_t path_len) {
    char path[1024];
    if (!copy_c_path(path_ptr, path_len, path, sizeof(path))) return -1;
    if (rmdir(path) != 0 && errno != ENOENT) return -1;
    return 0;
}
