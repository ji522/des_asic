# ============================================================================
# fm_arb_cdc.tcl —— 多时钟 Formality RTL vs 综合网表形式等价性验证
# ============================================================================
set DESIGN    des_arb_cdc_top
set PROJ_ROOT $::env(PROJ_ROOT)
set PDK_DIR   $::env(PDK_DIR)
set OUT_DIR   $::env(OUT_DIR)
set RPT_DIR   $::env(RPT_DIR)

set RTL_CORE [file join $PROJ_ROOT rtl core]
set RTL_AXI  [file join $PROJ_ROOT rtl axi]
set RTL_CDC  [file join $PROJ_ROOT rtl cdc]
set RTL_TOP  [file join $PROJ_ROOT rtl top]

set SVF [file join $OUT_DIR ${DESIGN}.svf]
if {![file exists $SVF]} { error "SVF missing: $SVF" }

set synopsys_auto_setup true
set search_path [list . $RTL_CORE $RTL_AXI $RTL_CDC $RTL_TOP $PDK_DIR]
read_db [file join $PDK_DIR NangateOpenCellLibrary_typical.db]
set_svf $SVF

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

read_verilog -container r -libname WORK -01 $rtl_files
set_top r:/WORK/$DESIGN

read_verilog -container i -libname WORK -01 [file join $OUT_DIR ${DESIGN}_netlist.v]
set_top i:/WORK/$DESIGN

match
verify

report_status                > [file join $RPT_DIR fm_status.rpt]
report_unread_endpoints -all > [file join $RPT_DIR fm_unread_endpoints.rpt]
report_unmatched_points      > [file join $RPT_DIR fm_unmatched_points.rpt]
report_dont_verify_points    > [file join $RPT_DIR fm_dont_verify.rpt]
report_constants             > [file join $RPT_DIR fm_constants.rpt]
report_black_boxes           > [file join $RPT_DIR fm_black_boxes.rpt]
report_guidance              > [file join $RPT_DIR fm_guidance.rpt]
exit
