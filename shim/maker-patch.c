/* Link against the bundled i386 glibc without host libc headers. */
extern int getpagesize(void);
extern int mprotect(void *address, unsigned long size, int protection);
extern long write(int fd, const void *buffer, unsigned long size);
extern int unsetenv(const char *name);
extern void _exit(int status) __attribute__((noreturn));

enum {
    page_read = 1,
    page_write = 2,
    page_execute = 4
};

static void patch_error(void)
{
    static const char message[] = "Error: Could not apply the FrameMaker Beta 2 compatibility patch. Run ./setup.sh.\n";
    write(2, message, sizeof(message) - 1);
    _exit(1);
}

static void patch_bytes(unsigned long address, const unsigned char *expected,
                        unsigned long size, unsigned long offset,
                        const unsigned char *replacement, unsigned long length)
{
    volatile unsigned char *bytes = (volatile unsigned char *)address;
    const unsigned long page_size = (unsigned long)getpagesize();
    void *page = (void *)((address + offset) & ~(page_size - 1));

    for (unsigned long i = 0; i < size; ++i) {
        if (bytes[i] != expected[i])
            patch_error();
    }

    if (mprotect(page, page_size, page_read | page_write) != 0)
        patch_error();
    for (unsigned long i = 0; i < length; ++i)
        bytes[offset + i] = replacement[i];
    if (mprotect(page, page_size, page_read | page_execute) != 0)
        patch_error();
}

static void patch_byte(unsigned long address, const unsigned char *expected,
                       unsigned long size, unsigned long offset, unsigned char value)
{
    patch_bytes(address, expected, size, offset, &value, 1);
}

__attribute__((constructor))
static void patch_maker(void)
{
    static const unsigned char expiry[] = {0x3d, 0x7f, 0xc9, 0x00, 0x00, 0x7e, 0x29};
    static const unsigned char start_broker[] = {0x55, 0x89, 0xe5, 0x53, 0x6a, 0x00};
    static const unsigned char start_tracking[] = {0x55, 0x89, 0xe5, 0x83, 0xec, 0x18, 0x57};
    static const unsigned char refresh_tracking[] = {0x55, 0x89, 0xe5, 0x83, 0xec, 0x18, 0x53};
    static const unsigned char stop_tracking[] = {0x55, 0x89, 0xe5, 0x83, 0xec, 0x18, 0x57};
    static const unsigned char success[] = {0x31, 0xc0, 0xc3};
    /* nlfreshen expects the broker's tracking-active status. */
    static const unsigned char tracking_active[] = {0xb8, 0xd0, 0x00, 0x00, 0x00, 0xc3};

    /* betacheck: skip the expiry exit for this archived build. */
    patch_byte(0x083090b0UL, expiry, sizeof(expiry), 5, 0xeb);

    /* Keep the local personal license reader and skip broker transport. */
    patch_bytes(0x081dbce0UL, start_broker, sizeof(start_broker), 0, success, sizeof(success));
    patch_bytes(0x081dc030UL, start_tracking, sizeof(start_tracking), 0, success, sizeof(success));
    patch_bytes(0x081dc130UL, refresh_tracking, sizeof(refresh_tracking), 0, tracking_active,
                sizeof(tracking_active));
    patch_bytes(0x081dc200UL, stop_tracking, sizeof(stop_tracking), 0, success, sizeof(success));
    unsetenv("LD_PRELOAD");
}
