ENTRY(mainCRTStartup)
SECTIONS {
 . = 0x140001000;
 .text : { *(.text .text.*) }
 . = ALIGN(0x1000);
 .rdata : { *(.rodata .rodata.*) }
 . = ALIGN(0x1000);
 .data : { QUAD(0x140000000); *(.data .data.*) }
 . = ALIGN(0x1000);
 .bss (NOLOAD) : { *(.bss .bss.*) *(COMMON) }
 . = ALIGN(0x1000);
 .idata : { *(.idata) }
 /DISCARD/ : { *(.eh_frame*) *(.comment*) *(.note*) *(.gnu*) *(.got*) }
}
