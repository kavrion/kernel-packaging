/*
 * Kavrion official initramfs init.
 *
 * Runs as PID 1 from the initramfs, resolves the root filesystem from the
 * kernel command line (root=, UUID=, LABEL= or a small /dev ext4 probe
 * fallback), mounts it read-write at /mnt, mounts the system pseudo
 * filesystems, chroots and execs systemd. It is freestanding (no libc) and is
 * linked with init.ld at 0x400000.
 */

typedef unsigned long u64;
typedef long i64;
typedef unsigned int u32;
typedef unsigned short u16;
typedef unsigned char u8;

#define SYS_read 0
#define SYS_write 1
#define SYS_open 2
#define SYS_close 3
#define SYS_lseek 8
#define SYS_pause 34
#define SYS_execve 59
#define SYS_chdir 80
#define SYS_mkdir 83
#define SYS_chroot 161
#define SYS_mount 165
#define SYS_umount2 166
#define SYS_reboot 169
#define SYS_getdents64 217
#define SYS_ioctl 16

#define O_RDONLY 0
#define O_WRONLY 1
#define O_TRUNC 01000
#define O_CREAT 0100
#define O_DIRECTORY 0200000
#define O_RDWR 2
#define MS_RDONLY 1

#define LOOP_SET_FD 0x4c00
#define LOOP_CTL_GET_FREE 0x4c82

#define MAX_CMDLINE 1024
#define MAX_PATH 256
#define MAX_NAME 64
#define MAX_DEVS 64

static volatile u64 keep_data = 0x4b415652494f4eULL;

static long syscall0(long nr) {
    long ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(nr) : "rcx", "r11", "memory");
    return ret;
}

static long syscall1(long nr, long a1) {
    long ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(nr), "D"(a1) : "rcx", "r11", "memory");
    return ret;
}

static long syscall2(long nr, long a1, long a2) {
    long ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(nr), "D"(a1), "S"(a2)
                     : "rcx", "r11", "memory");
    return ret;
}

static long syscall3(long nr, long a1, long a2, long a3) {
    long ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(nr), "D"(a1), "S"(a2), "d"(a3)
                     : "rcx", "r11", "memory");
    return ret;
}

static long syscall5(long nr, long a1, long a2, long a3, long a4, long a5) {
    long ret;
    register long r10 __asm__("r10") = a4;
    register long r8 __asm__("r8") = a5;
    __asm__ volatile("syscall" : "=a"(ret)
                     : "a"(nr), "D"(a1), "S"(a2), "d"(a3), "r"(r10), "r"(r8)
                     : "rcx", "r11", "memory");
    return ret;
}

void *memset(void *dest, int value, u64 count) {
    u8 *bytes = (u8 *)dest;
    for (u64 i = 0; i < count; i++) bytes[i] = (u8)value;
    return dest;
}

void *memcpy(void *dest, const void *source, u64 count) {
    u8 *to = (u8 *)dest;
    const u8 *from = (const u8 *)source;
    for (u64 i = 0; i < count; i++) to[i] = from[i];
    return dest;
}

static u64 str_len(const char *s) {
    u64 n = 0;
    while (s[n]) n++;
    return n;
}

static int str_eq(const char *a, const char *b) {
    while (*a && *b && *a == *b) {
        a++;
        b++;
    }
    return *a == *b;
}

static int starts_with(const char *s, const char *prefix) {
    while (*prefix) {
        if (*s++ != *prefix++) return 0;
    }
    return 1;
}

static int strn_eq_ci(const char *a, const char *b, u64 n) {
    for (u64 i = 0; i < n; i++) {
        char x = a[i];
        char y = b[i];
        if (x >= 'A' && x <= 'Z') x = (char)(x - 'A' + 'a');
        if (y >= 'A' && y <= 'Z') y = (char)(y - 'A' + 'a');
        if (x != y) return 0;
    }
    return 1;
}

static void copy_string(char *dest, const char *source, u64 max) {
    u64 i = 0;
    while (i + 1 < max && source[i]) {
        dest[i] = source[i];
        i++;
    }
    dest[i] = 0;
}

static void write_str(const char *s) {
    syscall3(SYS_write, 1, (long)s, (long)str_len(s));
}

static void write_dec(i64 value) {
    char buffer[24];
    int index = 23;
    buffer[index] = 0;
    u64 magnitude = value < 0 ? (u64)(-value) : (u64)value;
    if (magnitude == 0) buffer[--index] = '0';
    while (magnitude > 0) {
        buffer[--index] = (char)('0' + magnitude % 10);
        magnitude /= 10;
    }
    if (value < 0) buffer[--index] = '-';
    write_str(&buffer[index]);
}

static void fail(const char *what, long rc) {
    write_str("kavrion-init: ");
    write_str(what);
    write_str(" rc=");
    write_dec(rc);
    write_str("\n");
    for (;;) syscall0(SYS_pause);
}

static void make_path(char *dest, const char *prefix, const char *suffix, u64 max) {
    u64 i = 0;
    while (prefix[i] && i + 1 < max) {
        dest[i] = prefix[i];
        i++;
    }
    u64 j = 0;
    while (suffix[j] && i + 1 < max) {
        dest[i++] = suffix[j++];
    }
    dest[i] = 0;
}

static void make_dev_path(char *dest, const char *name, u64 max) {
    u64 i = 0;
    const char *prefix = "/dev/";
    while (prefix[i] && i + 1 < max) {
        dest[i] = prefix[i];
        i++;
    }
    u64 j = 0;
    while (name[j] && i + 1 < max) {
        dest[i++] = name[j++];
    }
    dest[i] = 0;
}

static int has_option(const char *cmdline, const char *name) {
    u64 n = str_len(name);
    const char *p = cmdline;
    while (*p) {
        while (*p == ' ' || *p == '\t' || *p == '\n') p++;
        const char *start = p;
        while (*p && *p != ' ' && *p != '\t' && *p != '\n') p++;
        u64 len = (u64)(p - start);
        if (len == n && strn_eq_ci(start, name, n)) return 1;
    }
    return 0;
}

static int get_value(const char *cmdline, const char *key, char *out, u64 out_max) {
    u64 key_len = str_len(key);
    const char *p = cmdline;
    while (*p) {
        while (*p == ' ' || *p == '\t' || *p == '\n') p++;
        const char *start = p;
        while (*p && *p != ' ' && *p != '\t' && *p != '\n') p++;
        u64 len = (u64)(p - start);
        if (len > key_len && strn_eq_ci(start, key, key_len) && start[key_len] == '=') {
            u64 value_len = len - key_len - 1;
            if (value_len + 1 > out_max) value_len = out_max - 1;
            for (u64 i = 0; i < value_len; i++) out[i] = start[key_len + 1 + i];
            out[value_len] = 0;
            return 1;
        }
    }
    return 0;
}

static void format_uuid(const u8 *uuid, char *out) {
    const char *hex = "0123456789abcdef";
    u64 pos = 0;
    for (int i = 0; i < 16; i++) {
        if (i == 4 || i == 6 || i == 8 || i == 10) out[pos++] = '-';
        out[pos++] = hex[uuid[i] >> 4];
        out[pos++] = hex[uuid[i] & 0xf];
    }
    out[pos] = 0;
}

static int read_file(const char *path, char *buffer, u64 max) {
    long fd = syscall3(SYS_open, (long)path, O_RDONLY, 0);
    if (fd < 0) return (int)fd;
    long read = syscall3(SYS_read, fd, (long)buffer, (long)(max - 1));
    syscall1(SYS_close, fd);
    if (read < 0) return (int)read;
    buffer[read] = 0;
    return (int)read;
}

static void copy_resolv_conf_to_root(void) {
    char buffer[256];
    int length = read_file("/etc/resolv.conf", buffer, sizeof(buffer));
    if (length <= 0) return;
    long fd = syscall3(SYS_open, (long)"/mnt/etc/resolv.conf",
                       O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) {
        write_str("kavrion-init: resolv.conf copy failed\n");
        return;
    }
    long written = syscall3(SYS_write, fd, (long)buffer, (long)length);
    syscall1(SYS_close, fd);
    if (written != length) write_str("kavrion-init: resolv.conf write failed\n");
}



static void collect_dev_names(char names[MAX_DEVS][MAX_NAME], int *count);

static int str_eq_len(const char *a, const char *b, u64 n) {
    for (u64 i = 0; i < n; i++) {
        if (a[i] != b[i]) return 0;
    }
    return 1;
}

static void itoa_u32(unsigned int value, char *out) {
    char tmp[16];
    int n = 0;
    if (value == 0) {
        out[0] = '0';
        out[1] = 0;
        return;
    }
    while (value > 0 && n < 15) {
        tmp[n++] = (char)('0' + (value % 10));
        value /= 10;
    }
    int i = 0;
    while (n > 0) out[i++] = tmp[--n];
    out[i] = 0;
}

static void mkdir_p(char *path) {
    char buffer[MAX_PATH];
    u64 len = str_len(path);
    if (len + 1 >= sizeof(buffer)) return;
    copy_string(buffer, path, sizeof(buffer));
    for (u64 i = 1; i < len; i++) {
        if (buffer[i] == '/') {
            buffer[i] = 0;
            syscall2(SYS_mkdir, (long)buffer, 0755);
            buffer[i] = '/';
        }
    }
    syscall2(SYS_mkdir, (long)buffer, 0755);
}

static int block_device_is_iso(const char *dev_path) {
    long fd = syscall3(SYS_open, (long)dev_path, O_RDONLY, 0);
    if (fd < 0) return 0;
    if (syscall3(SYS_lseek, fd, 32768, 0) != 32768) {
        syscall1(SYS_close, fd);
        return 0;
    }
    u8 buffer[2048];
    long got = syscall3(SYS_read, fd, (long)buffer, 2048);
    syscall1(SYS_close, fd);
    if (got != 2048) return 0;
    return buffer[0] == 1 && str_eq_len((const char *)&buffer[1], "CD001", 5);
}

static int find_iso_medium(char *out, u64 max) {
    char names[MAX_DEVS][MAX_NAME];
    int count = 0;
    collect_dev_names(names, &count);
    for (int i = 0; i < count; i++) {
        if (starts_with(names[i], "loop")) continue;
        char dev_path[MAX_PATH];
        make_dev_path(dev_path, names[i], sizeof(dev_path));
        if (block_device_is_iso(dev_path)) {
            copy_string(out, dev_path, max);
            return 1;
        }
    }
    return 0;
}

static long open_squashfs_in_iso(void) {
    const char *candidates[2] = {
        "/run/kavrion/iso/arch/x86_64/airootfs.sfs",
        "/run/kavrion/iso/arch/airootfs.sfs",
    };
    for (int i = 0; i < 2; i++) {
        long fd = syscall3(SYS_open, (long)candidates[i], O_RDONLY, 0);
        if (fd >= 0) return fd;
    }
    return -1;
}

static void mount_live_root(void) {
    write_str("X (Kavrion): live medium starting\n");
    char medium[MAX_PATH];
    if (!find_iso_medium(medium, sizeof(medium))) fail("no ISO9660 medium", 0);
    write_str("X (Kavrion): medium ");
    write_str(medium);
    write_str("\n");

    mkdir_p("/run/kavrion/iso");
    mkdir_p("/run/kavrion/lower");
    mkdir_p("/run/kavrion/cow/upper");
    mkdir_p("/run/kavrion/cow/work");

    long rc = syscall5(SYS_mount, (long)medium, (long)"/run/kavrion/iso",
                       (long)"iso9660", MS_RDONLY, 0);
    if (rc != 0) fail("mount iso9660", rc);
    write_str("X (Kavrion): ISO9660 mounted\n");

    long image = open_squashfs_in_iso();
    if (image < 0) fail("airootfs.sfs missing", image);

    long control = syscall3(SYS_open, (long)"/dev/loop-control", O_RDWR, 0);
    if (control < 0) fail("open loop-control", control);
    long index = syscall3(SYS_ioctl, control, LOOP_CTL_GET_FREE, 0);
    syscall1(SYS_close, control);
    if (index < 0) fail("loop get_free", index);
    char digits[16];
    itoa_u32((unsigned int)index, digits);
    char loop_path[64];
    copy_string(loop_path, "/dev/loop", sizeof(loop_path));
    u64 base = str_len(loop_path);
    u64 d = 0;
    while (digits[d] && base + d + 1 < sizeof(loop_path)) {
        loop_path[base + d] = digits[d];
        d++;
    }
    loop_path[base + d] = 0;

    long loopfd = syscall3(SYS_open, (long)loop_path, O_RDONLY, 0);
    if (loopfd < 0) fail("open loop device", loopfd);
    rc = syscall3(SYS_ioctl, loopfd, LOOP_SET_FD, image);
    syscall1(SYS_close, image);
    syscall1(SYS_close, loopfd);
    if (rc != 0) fail("LOOP_SET_FD", rc);
    write_str("X (Kavrion): loop attached ");
    write_str(loop_path);
    write_str("\n");

    rc = syscall5(SYS_mount, (long)loop_path, (long)"/run/kavrion/lower",
                  (long)"squashfs", MS_RDONLY, 0);
    if (rc != 0) fail("mount squashfs", rc);
    write_str("X (Kavrion): SquashFS mounted\n");

    long cow = syscall5(SYS_mount, (long)"tmpfs", (long)"/run/kavrion/cow",
                        (long)"tmpfs", 0, (long)"mode=0755");
    if (cow != 0) fail("mount cowspace", cow);
    mkdir_p("/run/kavrion/cow/upper");
    mkdir_p("/run/kavrion/cow/work");
    mkdir_p("/mnt");
    rc = syscall5(SYS_mount, (long)"overlay", (long)"/mnt", (long)"overlay", 0,
                  (long)"lowerdir=/run/kavrion/lower,upperdir=/run/kavrion/cow/upper,workdir=/run/kavrion/cow/work");
    if (rc != 0) fail("mount overlay", rc);
    write_str("X (Kavrion): overlay ready\n");
}

static int is_live_boot(const char *cmdline) {
    if (has_option(cmdline, "kavrion.live=1")) return 1;
    char root[64];
    if (get_value(cmdline, "root", root, sizeof(root))) {
        if (str_eq(root, "live") || starts_with(root, "live:")) return 1;
    }
    return 0;
}

struct Ext4Probe {
    int present;
    u8 uuid[16];
    char label[17];
};

static void probe_ext4(const char *path, struct Ext4Probe *probe) {
    probe->present = 0;
    long fd = syscall3(SYS_open, (long)path, O_RDONLY, 0);
    if (fd < 0) return;
    if (syscall3(SYS_lseek, fd, 1024, 0) != 1024) {
        syscall1(SYS_close, fd);
        return;
    }
    u8 sb[1024];
    long read = syscall3(SYS_read, fd, (long)sb, 1024);
    syscall1(SYS_close, fd);
    if (read != 1024) return;
    if (sb[56] != 0x53 || sb[57] != 0xef) return;
    probe->present = 1;
    for (int i = 0; i < 16; i++) probe->uuid[i] = sb[104 + i];
    for (int i = 0; i < 16; i++) probe->label[i] = (char)sb[120 + i];
    probe->label[16] = 0;
    for (int i = 15; i >= 0; i--) {
        if (probe->label[i] == 0) continue;
        probe->label[i + 1] = 0;
        break;
    }
    probe->label[16] = 0;
}

struct RootSpec {
    int kind;
    char value[128];
};

#define ROOT_ANY 0
#define ROOT_DEV 1
#define ROOT_UUID 2
#define ROOT_LABEL 3

static void parse_root_spec(const char *raw, struct RootSpec *spec) {
    spec->kind = ROOT_ANY;
    spec->value[0] = 0;
    if (!raw[0] || str_eq(raw, "auto")) return;
    if (starts_with(raw, "/dev/")) {
        spec->kind = ROOT_DEV;
        copy_string(spec->value, raw, sizeof(spec->value));
    } else if (starts_with(raw, "UUID=")) {
        spec->kind = ROOT_UUID;
        copy_string(spec->value, raw + 5, sizeof(spec->value));
    } else if (starts_with(raw, "LABEL=")) {
        spec->kind = ROOT_LABEL;
        copy_string(spec->value, raw + 6, sizeof(spec->value));
    } else if (starts_with(raw, "PARTUUID=")) {
        write_str("kavrion-init: PARTUUID not supported; scanning ext4 devices\n");
    } else {
        spec->kind = ROOT_DEV;
        copy_string(spec->value, raw, sizeof(spec->value));
    }
}

static int candidate_matches(const struct RootSpec *spec, const char *dev_path,
                             const struct Ext4Probe *probe) {
    if (spec->kind == ROOT_ANY) return 1;
    if (spec->kind == ROOT_DEV) return str_eq(dev_path, spec->value);
    if (spec->kind == ROOT_UUID) {
        char formatted[37];
        format_uuid(probe->uuid, formatted);
        u64 len = str_len(spec->value);
        return len == 36 && strn_eq_ci(formatted, spec->value, 36);
    }
    if (spec->kind == ROOT_LABEL) return str_eq(probe->label, spec->value);
    return 0;
}

static int check_init_on_mount(const char *init_path) {
    char full[MAX_PATH];
    make_path(full, "/mnt", init_path, sizeof(full));
    long fd = syscall3(SYS_open, (long)full, O_RDONLY, 0);
    if (fd < 0) return 0;
    syscall1(SYS_close, fd);
    return 1;
}

static int try_mount_root(const char *dev_path, const char *fstype, const char *data,
                          int flags, const char *init_path) {
    long rc = syscall5(SYS_mount, (long)dev_path, (long)"/mnt", (long)fstype, flags,
                       (long)data);
    if (rc != 0) return (int)rc;
    if (check_init_on_mount(init_path)) return 0;
    syscall2(SYS_umount2, (long)"/mnt", 0);
    return -2;
}

static void collect_dev_names(char names[MAX_DEVS][MAX_NAME], int *count) {
    *count = 0;
    long fd = syscall3(SYS_open, (long)"/dev", O_RDONLY | O_DIRECTORY, 0);
    if (fd < 0) return;
    u8 buffer[2048];
    for (;;) {
        long bytes = syscall3(SYS_getdents64, fd, (long)buffer, (long)sizeof(buffer));
        if (bytes <= 0) break;
        long offset = 0;
        while (offset < bytes && *count < MAX_DEVS) {
            u16 reclen = (u16)(buffer[offset + 16] | (buffer[offset + 17] << 8));
            if (reclen < 20 || offset + reclen > bytes) break;
            u8 dtype = buffer[offset + 18];
            const char *name = (const char *)&buffer[offset + 19];
            /* Block devices carry DT_BLK=6; fixed char nodes must not be
             * opened because console reads can block. */
            if (dtype == 6 && !str_eq(name, ".") && !str_eq(name, "..")) {
                copy_string(names[*count], name, MAX_NAME);
                (*count)++;
            }
            offset += reclen;
        }
    }
    syscall1(SYS_close, fd);
}

static int mount_pseudo(const char *source, const char *target, const char *fstype,
                        const char *data) {
    char path[MAX_PATH];
    make_path(path, "/mnt", target, sizeof(path));
    mkdir_p(path);
    long rc = syscall5(SYS_mount, (long)source, (long)path, (long)fstype, 0,
                       (long)data);
    if (rc != 0) {
        write_str("kavrion-init: mount ");
        write_str(target);
        write_str(" failed rc=");
        write_dec(rc);
        write_str("\n");
        return 0;
    }
    return 1;
}

static const char *const ENV[] = {
    "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin",
    "HOME=/root",
    "USER=root",
    "LOGNAME=root",
    "SHELL=/bin/bash",
    "SYSTEMD_COLORS=0",
    "SYSTEMD_LOG_LEVEL=info",
    "TERM=dumb",
    0
};

__attribute__((section(".text._start"), noreturn)) void _start(void) {
    if (keep_data == 0) fail("data segment", 0);

    char cmdline[MAX_CMDLINE];
    cmdline[0] = 0;
    if (syscall5(SYS_mount, (long)"proc", (long)"/proc", (long)"proc", 0, 0) == 0) {
        (void)read_file("/proc/cmdline", cmdline, sizeof(cmdline));
    } else {
        write_str("kavrion-init: proc mount failed; using defaults\n");
    }
    if (!cmdline[0]) {
        const char *fallback = "root=auto";
        copy_string(cmdline, fallback, sizeof(cmdline));
    }
    write_str("kavrion-init: cmdline=");
    write_str(cmdline);
    write_str("\n");

    char root_raw[128];
    char init_path[MAX_PATH];
    char rootfstype[32];
    char rootflags[256];
    root_raw[0] = 0;
    init_path[0] = 0;
    rootfstype[0] = 0;
    rootflags[0] = 0;
    get_value(cmdline, "root", root_raw, sizeof(root_raw));
    get_value(cmdline, "init", init_path, sizeof(init_path));
    get_value(cmdline, "rootfstype", rootfstype, sizeof(rootfstype));
    get_value(cmdline, "rootflags", rootflags, sizeof(rootflags));
    if (!init_path[0]) copy_string(init_path, "/usr/lib/systemd/systemd", sizeof(init_path));
    if (!rootfstype[0]) copy_string(rootfstype, "ext4", sizeof(rootfstype));
    if (!str_eq(rootfstype, "ext4")) {
        write_str("kavrion-init: rootfstype is not ext4; only ext4 is supported\n");
    }

    if (is_live_boot(cmdline)) {
        mount_live_root();
        if (!init_path[0]) {
            copy_string(init_path, "/usr/lib/systemd/systemd", sizeof(init_path));
        }
    } else {
        struct RootSpec spec;
        parse_root_spec(root_raw, &spec);
        int mount_flags = has_option(cmdline, "ro") && !has_option(cmdline, "rw") ? MS_RDONLY : 0;

        /* Drop the kernel's read-only boot mount before remounting root rw. */
        syscall2(SYS_umount2, (long)"/mnt", 0);

        int mounted = 0;
        char chosen[MAX_PATH];
        chosen[0] = 0;

        if (spec.kind == ROOT_DEV) {
            int rc = try_mount_root(spec.value, "ext4", rootflags, mount_flags, init_path);
            if (rc == 0) {
                mounted = 1;
                copy_string(chosen, spec.value, sizeof(chosen));
            } else {
                write_str("kavrion-init: root ");
                write_str(spec.value);
                write_str(" failed rc=");
                write_dec(rc);
                write_str("\n");
            }
        } else if (spec.kind == ROOT_UUID || spec.kind == ROOT_LABEL) {
            char names[MAX_DEVS][MAX_NAME];
            int count = 0;
            collect_dev_names(names, &count);
            for (int i = 0; i < count && !mounted; i++) {
                char dev_path[MAX_PATH];
                make_dev_path(dev_path, names[i], sizeof(dev_path));
                struct Ext4Probe probe;
                probe_ext4(dev_path, &probe);
                if (!probe.present || !candidate_matches(&spec, dev_path, &probe)) continue;
                int rc = try_mount_root(dev_path, "ext4", rootflags, mount_flags, init_path);
                if (rc == 0) {
                    mounted = 1;
                    copy_string(chosen, dev_path, sizeof(chosen));
                }
            }
        }

        if (!mounted) {
            char names[MAX_DEVS][MAX_NAME];
            int count = 0;
            collect_dev_names(names, &count);
            if (count == 0) write_str("kavrion-init: no devices in /dev\n");
            for (int i = 0; i < count && !mounted; i++) {
                char dev_path[MAX_PATH];
                make_dev_path(dev_path, names[i], sizeof(dev_path));
                struct Ext4Probe probe;
                probe_ext4(dev_path, &probe);
                if (!probe.present) continue;
                if (spec.kind != ROOT_ANY && !candidate_matches(&spec, dev_path, &probe)) continue;
                int rc = try_mount_root(dev_path, "ext4", rootflags, mount_flags, init_path);
                if (rc == 0) {
                    mounted = 1;
                    copy_string(chosen, dev_path, sizeof(chosen));
                }
            }
        }

        if (!mounted) {
            write_str("kavrion-init: no ext4 root with ");
            write_str(init_path);
            write_str("\n");
            for (;;) syscall0(SYS_pause);
        }
        write_str("X (Kavrion): root mounted ");
        write_str(chosen);
        write_str(" init=");
        write_str(init_path);
        write_str("\n");
    }

    copy_resolv_conf_to_root();

    if (!mount_pseudo("proc", "/proc", "proc", 0)) fail("mount /proc", 1);
    if (!mount_pseudo("sysfs", "/sys", "sysfs", 0)) fail("mount /sys", 1);
    if (!mount_pseudo("cgroup2", "/sys/fs/cgroup", "cgroup2", 0)) fail("mount /sys/fs/cgroup", 1);
    if (!mount_pseudo("devtmpfs", "/dev", "devtmpfs", 0)) fail("mount /dev", 1);
    if (!mount_pseudo("devpts", "/dev/pts", "devpts", 0)) fail("mount /dev/pts", 1);
    if (!mount_pseudo("tmpfs", "/dev/shm", "tmpfs", "mode=1777")) fail("mount /dev/shm", 1);
    if (!mount_pseudo("tmpfs", "/run", "tmpfs", "mode=0755")) fail("mount /run", 1);

    long rc = syscall1(SYS_chroot, (long)"/mnt");
    if (rc != 0) fail("chroot", rc);
    syscall1(SYS_chdir, (long)"/");

    const char *argv[3];
    argv[0] = init_path;
    argv[2] = 0;
    if (str_eq(init_path, "/usr/lib/systemd/systemd")) {
        /* Keep status on the console while logs go to the default journal target. */
        argv[1] = "--show-status=yes";
    } else {
        argv[1] = 0;
    }
    long exec_rc = syscall3(SYS_execve, (long)init_path, (long)argv, (long)ENV);
    fail("execve", exec_rc);
    syscall2(SYS_reboot, 0x4321fedc, 0);
    for (;;) syscall0(SYS_pause);
}
