/* init.ld — freestanding static image for the Kavrion initramfs init.
 *
 * The kernel loads /init from the cpio archive with the same ELF loader used
 * for every static userland fixture: text at 0x400000 (R-X), data/bss at the
 * next page (RW, non-executable), entry _start. The .data segment carries at
 * least one initialized word so the loader sees a non-empty file-backed RW
 * segment.
 */

ENTRY(_start)
OUTPUT_ARCH(i386:x86-64)

PHDRS
{
    text PT_LOAD FLAGS(5);  /* R + X */
    data PT_LOAD FLAGS(6);  /* R + W */
}

SECTIONS
{
    . = 0x400000;

    .text : ALIGN(0x1000)
    {
        *(.text._start)
        *(.text .text.*)
    } :text

    .rodata : ALIGN(0x1000)
    {
        *(.rodata .rodata.*)
        . = ALIGN(8);
    } :text

    . = ALIGN(0x1000);

    .data :
    {
        *(.data .data.*)
        *(.got .got.plt)
        . = ALIGN(8);
    } :data

    . = ALIGN(0x1000);
    .bss :
    {
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(8);
    } :data

    _end = .;

    /DISCARD/ :
    {
        *(.comment)
        *(.note .note.*)
        *(.eh_frame .eh_frame_hdr)
    }
}
