# ============================================================================
# pt_arb_cdc.tcl —— 多时钟 PrimeTime 静态时序分析 + 格雷码 CDC Datapath 专项核查
# ============================================================================
set DESIGN  des_arb_cdc_top
set PDK_DIR $::env(PDK_DIR)
set OUT_DIR $::env(OUT_DIR)
set RPT_DIR $::env(RPT_DIR)

if {![info exists synopsys_root]} {
    set synopsys_root /home/synopsys/pts/O-2018.06-SP1
}
set DW_LIB [file join $synopsys_root libraries syn dw_foundation.sldb]
set STD_DB [file join $PDK_DIR NangateOpenCellLibrary_typical.db]

set search_path [list . $PDK_DIR]
set link_path [list "*" $STD_DB $DW_LIB]

read_verilog [file join $OUT_DIR ${DESIGN}_netlist.v]
current_design $DESIGN
link
read_sdc [file join $OUT_DIR ${DESIGN}.sdc]

redirect -file [file join $RPT_DIR pt_check_timing.rpt] {check_timing -verbose}
redirect -file [file join $RPT_DIR pt_coverage.rpt]     {report_analysis_coverage}
redirect -file [file join $RPT_DIR pt_violators.rpt]    {report_constraint -all_violators}
redirect -file [file join $RPT_DIR pt_qor.rpt]          {report_qor}
redirect -file [file join $RPT_DIR pt_clock.rpt]        {report_clock}

set ff_ck   [all_registers -clock_pins]
set ff_d    [all_registers -data_pins]
set all_in  [all_inputs]
set all_out [all_outputs]

redirect -file [file join $RPT_DIR pt_timing_reg2reg.rpt] {report_timing -from $ff_ck -to $ff_d -max_paths 10 -slack_lesser_than 100 -significant_digits 4}
redirect -file [file join $RPT_DIR pt_timing_in2reg.rpt]  {report_timing -from $all_in -to $ff_d -max_paths 10 -slack_lesser_than 100 -significant_digits 4}
redirect -file [file join $RPT_DIR pt_timing_reg2out.rpt] {report_timing -from $ff_ck -to $all_out -max_paths 10 -slack_lesser_than 100 -significant_digits 4}
redirect -file [file join $RPT_DIR pt_timing_in2out.rpt]  {report_timing -from $all_in -to $all_out -max_paths 10 -slack_lesser_than 100 -significant_digits 4}
redirect -file [file join $RPT_DIR pt_hold.rpt]           {report_timing -delay_type min -from $ff_ck -to $ff_d -max_paths 10 -nworst 1 -slack_lesser_than 100 -significant_digits 4}
redirect -file [file join $RPT_DIR pt_timing.rpt]         {report_timing -max_paths 10 -nworst 1 -slack_lesser_than 100 -significant_digits 4}

# ---- 格雷码指针跨时钟域最大数据通路延迟专项核查（解除 asynchronous 屏蔽后实测）----
remove_clock_groups -asynchronous -all
set wgray_ck [get_pins -hier *wgray_reg*/CK]
set wsync_d  [get_pins -hier *wgray_sync1_reg*/D]
set rgray_ck [get_pins -hier *rgray_reg*/CK]
set rsync_d  [get_pins -hier *rgray_sync1_reg*/D]

# 取收发两侧最快时钟周期 4.0ns 作为严苛上限（防止格雷码相邻跳变偏斜超过 1 周期）
set_max_delay 4.0 -ignore_clock_latency -from $wgray_ck -to $wsync_d
set_max_delay 4.0 -ignore_clock_latency -from $rgray_ck -to $rsync_d

redirect -file [file join $RPT_DIR pt_cdc_gray_datapath.rpt] {
    puts "=== Gray-Code Pointer wgray -> wgray_sync1 (Max Delay 4.0ns) ==="
    report_timing -from $wgray_ck -to $wsync_d -max_paths 10 -significant_digits 4
    puts "=== Gray-Code Pointer rgray -> rgray_sync1 (Max Delay 4.0ns) ==="
    report_timing -from $rgray_ck -to $rsync_d -max_paths 10 -significant_digits 4
}
exit
