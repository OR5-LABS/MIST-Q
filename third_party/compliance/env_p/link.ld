/* MIST-Q adaptation of riscv-tests env/p/link.ld.

   The MIST-Q SoC is Harvard-split (see shared/sw/link.ld and rtl/mist_q_soc.sv):
   instructions are fetched from IMEM at 0x0000_0000 (32 KB) and data lives in
   DRAM at 0x8000_0000 (32 KB), which is the only region the data port can
   write. So the test image is linked in two pieces: .text.init/.text/.rodata
   into IMEM (loaded with +IMEM) and .tohost/.data/.bss into DRAM (loaded with
   +DMEM). The riscv-tests body itself is unmodified; only the addresses
   differ from upstream's single 0x8000_0000 region. */
OUTPUT_ARCH( "riscv" )
ENTRY(_start)

SECTIONS
{
  . = 0x00000000;
  .text.init : { *(.text.init) }
  . = ALIGN(0x40);
  .text      : { *(.text) *(.text.*) }
  . = ALIGN(0x40);
  .rodata    : { *(.rodata) *(.rodata.*) *(.srodata*) }
  . = ALIGN(4);

  . = 0x80000000;
  .tohost    : { *(.tohost) }
  . = ALIGN(8);
  .data      : { *(.data) *(.data.*) *(.sdata*) *(.sdata.*) }
  . = ALIGN(8);
  .bss       : { *(.bss) *(.bss.*) *(.sbss*) *(COMMON) }
  . = ALIGN(8);
  _end = .;
}
