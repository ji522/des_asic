# ============================================================================
# pt_arb.tcl —— 单时钟 PrimeTime 静态时序分析
# ============================================================================
set DESIGN  des_arb_soc_top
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

set data_in [remove_from_collection [remove_from_collection [all_inputs] [get_ports clk]] [get_ports rst_n]]
set ff_ck   [all_registers -clock_pins]
set ff_d    [all_registers -data_pins]

redirect -file [file join $RPT_DIR pt_timing_reg2reg.rpt] {report_timing -from $ff_ck -to $ff_d -max_paths 10 -slack_lesser_than 100 -significant_digits 4}
redirect -file [file join $RPT_DIR pt_timing_in2reg.rpt]  {report_timing -from $data_in -to $ff_d -max_paths 10 -slack_lesser_than 100 -significant_digits 4}
redirect -file [file join $RPT_DIR pt_timing_reg2out.rpt] {report_timing -from $ff_ck -to [all_outputs] -max_paths 10 -slack_lesser_than 100 -significant_digits 4}
redirect -file [file join $RPT_DIR pt_timing_in2out.rpt]  {report_timing -from $data_in -to [all_outputs] -max_paths 10 -slack_lesser_than 100 -significant_digits 4}
redirect -file [file join $RPT_DIR pt_hold.rpt]           {report_timing -delay_type min -from $ff_ck -to $ff_d -max_paths 10 -nworst 1 -slack_lesser_than 100 -significant_digits 4}
redirect -file [file join $RPT_DIR pt_timing.rpt]         {report_timing -max_paths 10 -nworst 1 -slack_lesser_than 100 -significant_digits 4}
exit
