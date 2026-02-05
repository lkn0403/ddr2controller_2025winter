verdiSetActWin -dock widgetDock_<Message>
debImport "-sverilog" "-f" \
          "/home/urp03/lkn/DDR2_Memory_Controller/script/../script/filelist_step2.f"
verdiSetActWin -dock widgetDock_MTB_SOURCE_TAB_1
verdiWindowResize -win $_Verdi_1 "524" "227" "900" "700"
verdiWindowResize -win $_Verdi_1 "0" "23" "2560" "1377"
verdiSetActWin -dock widgetDock_<Inst._Tree>
srcHBSelect "SAL_TB_TOP.u_dram_ctrl" -win $_nTrace1
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.BK\[0\]" -win $_nTrace1
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.u_sched" -win $_nTrace1
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.u_sched" -win $_nTrace1
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.u_wr_ctrl" -win $_nTrace1 -add
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.apb_if" -win $_nTrace1 -add
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.axi_ar_if" -win $_nTrace1 -add
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.axi_aw_if" -win $_nTrace1 -add
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.axi_aw_internal_if" -win $_nTrace1 -add
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.axi_b_if" -win $_nTrace1 -add
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.axi_r_if" -win $_nTrace1 -add
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.axi_w_if" -win $_nTrace1 -add
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.bk_if" -win $_nTrace1 -add
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.dfi_ctrl_if" -win $_nTrace1 -add
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.dfi_rd_if" -win $_nTrace1 -add
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.dfi_wr_if" -win $_nTrace1 -add
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.sched_if" -win $_nTrace1 -add
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.timing_if" -win $_nTrace1 -add
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.BK\[0\]" -win $_nTrace1 -add
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.u_sched" -win $_nTrace1
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.u_sched" -win $_nTrace1
srcTBInvokeSim
verdiSetActWin -win $_InteractiveConsole_2
verdiSetActWin -dock widgetDock_<Member>
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.u_sched" -win $_nTrace1
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.BK\[0\]" -win $_nTrace1 -add
verdiSetActWin -dock widgetDock_<Inst._Tree>
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.u_sched" -win $_nTrace1
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.u_sched" -win $_nTrace1
wvCreateWindow
srcHBAddObjectToWave -clipboard
wvDrop -win $_nWave3
verdiDockWidgetMaximize -dock windowDock_nWave_3
srcSignalView -on
verdiSetActWin -dock widgetDock_<Signal_List>
srcSignalView -off
srcSignalView -on
srcSignalView -off
srcSignalView -on
verdiDockWidgetRestore -dock windowDock_nWave_3
verdiSetActWin -dock widgetDock_<Inst._Tree>
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.BK\[0\].u_bank_ctrl" -win $_nTrace1
srcHBSelect "SAL_TB_TOP.u_dram_ctrl.BK\[0\].u_bank_ctrl" -win $_nTrace1
wvScrollDown -win $_nWave3 1
verdiSetActWin -win $_nWave3
debExit
