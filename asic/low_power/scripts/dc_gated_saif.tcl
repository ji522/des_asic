# ============================================================================
# dc_gated_saif.tcl —— 自动时钟门控（ICG）综合 + saif_map 精确反标功耗分析
# ============================================================================
set DESIGN    des_arb_cdc_top
set FLOW_ROOT [file normalize .]
set PROJ_ROOT $::env(PROJ_ROOT)
set PDK_DIR   $::env(PDK_DIR)
set SAIF_FILE $::env(SAIF_FILE)
set OUT_DIR   $::env(OUT_DIR_GATED)
set RPT_DIR   $::env(RPT_DIR_GATED)
file mkdir $OUT_DIR $RPT_DIR

if {![info exists synopsys_root]} {
    set synopsys_root /home/synopsys/syn/O-2018.06-SP1
}
set DW_LIB [file join $synopsys_root libraries syn dw_foundation.sldb]
set STD_DB [file join $PDK_DIR NangateOpenCellLibrary_typical.db]

set RTL_CORE [file join $PROJ_ROOT rtl core]
set RTL_AXI  [file join $PROJ_ROOT rtl axi]
set RTL_CDC  [file join $PROJ_ROOT rtl cdc]
set RTL_TOP  [file join $PROJ_ROOT rtl top]

set search_path [list . $RTL_CORE $RTL_AXI $RTL_CDC $RTL_TOP $PDK_DIR]
set target_library [list $STD_DB]
set link_library [list "*" $STD_DB $DW_LIB]
set synthetic_library [list $DW_LIB]

set verilogout_no_tri true
set verilogout_equation false
set_svf [file join $OUT_DIR ${DESIGN}.svf]

saif_map -start

set rtl_files [list \
    [file join $RTL_CORE key_ram_gen.v] \
    [file join $RTL_CORE des_pipe_round_fb.v] \
    [file join $RTL_CORE des_pipeline_fb.v] \
    [file join $RTL_CDC  cdc_sync.v] \
    [file join $RTL_CDC  async_fifo.v] \
    [file join $RTL_CDC  async_axis_fifo.v] \
    [file join $RTL_AXI  sync_fifo.v] \
    [file join $RTL_AXI  des_axis_wrap.v] \
    [file join $RTL_AXI  des_axil_regs.v] \
    [file join $RTL_AXI  axis_arb2.v] \
    [file join $RTL_AXI  axis_arb_regs.v] \
    [file join $RTL_AXI  axil_2to1_demux.v] \
    [file join $RTL_TOP  des_soc_top.v] \
    [file join $RTL_TOP  des_arb_soc_top.v] \
    [file join $RTL_TOP  des_arb_cdc_top.v] \
]

analyze -format verilog $rtl_files
elaborate $DESIGN
current_design $DESIGN
link
source [file join $FLOW_ROOT constraints des_arb_cdc.sdc]

read_saif -input $SAIF_FILE -instance_name tb_des_arb_cdc_soc/dut -auto_map_names -verbose

check_design > [file join $RPT_DIR dc_check_design.rpt]
check_timing > [file join $RPT_DIR dc_check_timing.rpt]

set_clock_gating_style -sequential_cell latch \
                       -positive_edge_logic integrated \
                       -control_point before \
                       -minimum_bitwidth 2

compile_ultra -gate_clock

set n_icg [sizeof_collection [get_cells -hier -quiet -filter "ref_name =~ CLKGATE*"]]
puts "CLOCK GATING: ICG cells = $n_icg"

reset_switching_activity
read_saif -input $SAIF_FILE -instance_name tb_des_arb_cdc_soc/dut -auto_map_names -verbose > [file join $RPT_DIR dc_saif_read.rpt]
report_saif -hier > [file join $RPT_DIR dc_saif_status.rpt]

report_area   -hierarchy > [file join $RPT_DIR dc_area.rpt]
report_qor                > [file join $RPT_DIR dc_qor.rpt]
report_clock              > [file join $RPT_DIR dc_clock.rpt]
report_power -analysis_effort high > [file join $RPT_DIR dc_power_saif.rpt]
report_power -hierarchy            > [file join $RPT_DIR dc_power_hier.rpt]

write -format verilog -hierarchy -output [file join $OUT_DIR ${DESIGN}_netlist.v]
write_sdc [file join $OUT_DIR ${DESIGN}.sdc]
exit
