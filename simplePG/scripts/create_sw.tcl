# Stage 6C: create the Vitis workspace (platform + bare-metal application)
# from sw/system_wrapper.xsa and build it.
# Usage (from the simplePG folder):
#   C:/Xilinx/Vitis/2020.2/bin/xsct.bat scripts/create_sw.tcl
# Result: sw/workspace/simple_pg_taps/Debug/simple_pg_taps.elf
set root [file normalize [file join [file dirname [info script]] ..]]
set ws   [file join $root sw workspace]
set xsa  [file join $root sw system_wrapper.xsa]
if {![file exists $xsa]} { error "Run scripts/export_xsa.tcl in Vivado first ($xsa not found)" }

file delete -force $ws
setws $ws

# Platform: standalone BSP on Cortex-A53 #0, UART1 as stdin/stdout.
platform create -name simple_pg_platform -hw $xsa -proc psu_cortexa53_0 -os standalone -no-boot-bsp
platform write
platform generate
domain active standalone_domain
bsp config stdin  psu_uart_1
bsp config stdout psu_uart_1
bsp regenerate
platform generate

# Application: empty template, then the sources from sw/src.
app create -name simple_pg_taps -platform simple_pg_platform -domain standalone_domain -template {Empty Application}
importsources -name simple_pg_taps -path [file join $root sw src]

# DDR is disabled in the PS, so code, data, stack and heap go to OCM (256 KB).
set ld [file join $ws simple_pg_taps src lscript.ld]
set fh [open $ld r]; set text [read $fh]; close $fh
regsub -all {>\s*psu_ddr_0_MEM_0} $text {> psu_ocm_ram_0_MEM_0} text
regsub {_STACK_SIZE = DEFINED\(_STACK_SIZE\) \? _STACK_SIZE : 0x[0-9A-Fa-f]+;} $text {_STACK_SIZE = DEFINED(_STACK_SIZE) ? _STACK_SIZE : 0x2000;} text
regsub {_HEAP_SIZE = DEFINED\(_HEAP_SIZE\) \? _HEAP_SIZE : 0x[0-9A-Fa-f]+;} $text {_HEAP_SIZE = DEFINED(_HEAP_SIZE) ? _HEAP_SIZE : 0x2000;} text
set fh [open $ld w]; puts -nonewline $fh $text; close $fh

app build -name simple_pg_taps
puts "ELF: [file join $ws simple_pg_taps Debug simple_pg_taps.elf]"
