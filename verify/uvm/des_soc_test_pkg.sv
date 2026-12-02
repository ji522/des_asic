// ============================================================================
// des_soc_test_pkg.sv —— 双 agent / RAL Predictor / virtual sequence / factory override 测试
//
// 验证目标：
//   T1 RAL 基本读写      ：经 uvm_reg::write/read -> adapter -> AXI-Lite -> predictor 闭环
//   T2 RAL 只读保护      ：对 RO 寄存器 status 发起写操作校验模型保护
//   T3 RAL mirror/update ：set() + update() + mirror(UVM_CHECK) 校验镜像一致性
//   T4 virtual sequence  ：同一 vseq 协调控制面 RAL 与数据面 AXIS 跑满 58 笔加解密+随机反压
//   T5 factory override  ：axil_seq_item -> axil_seq_item_dbg 类型覆盖验证
//   T6 在途换钥硬件拦截  ：数据在途期间写 KEY_HI，检验 REKEY_ERR 置位、原密钥保持与 CLR_ERR 清零
// ============================================================================
package des_soc_test_pkg;

    import uvm_pkg::*;
    import des_uvm_pkg::*;
    import des_axil_pkg::*;
    import des_ral_frontdoor_pkg::*;
    import des_ral_pkg::*;
    import des_ral_adapter_pkg::*;
    import des_soc_env_pkg::*;
    `include "uvm_macros.svh"

    // ---------------- 基础 test：构建配置与 RAL ----------------
    class des_soc_base_test extends uvm_test;
        `uvm_component_utils(des_soc_base_test)

        des_soc_env   env;
        des_uvm_cfg   cfg;
        des_reg_block ral;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);

            cfg = des_uvm_cfg::type_id::create("cfg");
            cfg.ctrl_via_axil = 1'b1;   // SoC 模式：控制信号完全由 AXI-Lite 寄存器驱动
            uvm_config_db#(des_uvm_cfg)::set(this, "env", "cfg", cfg);

            ral = des_reg_block::type_id::create("ral");
            ral.configure(null, "");
            ral.build();

            if (ral.uses_frontdoor) begin
                des_axil_frontdoor fd_proto;
                fd_proto = des_axil_frontdoor::type_id::create("fd_proto");
                ral.install_frontdoor(fd_proto);
            end

            uvm_config_db#(des_reg_block)::set(this, "env", "ral", ral);

            env = des_soc_env::type_id::create("env", this);
        endfunction

        function void end_of_elaboration_phase(uvm_phase phase);
            super.end_of_elaboration_phase(phase);
            uvm_top.print_topology();
        endfunction
    endclass

    // ---------------- 主测试 ----------------
    class des_soc_reg_test extends des_soc_base_test;
        `uvm_component_utils(des_soc_reg_test)

        int n_pass, n_err;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        // 等待子密钥预计算完成，避免撞入 KEY_BUSY 窗口
        task wait_key_ready();
            uvm_status_e   st;
            uvm_reg_data_t v;
            int unsigned   wd = 0;
            do begin
                ral.status.read(st, v);
                wd++;
            end while (v[0] != 1'b1 && wd < 50);
        endtask

        // T1：RAL 写读回环与 predictor 镜像同步
        task test_ral_basic();
            uvm_status_e   st;
            uvm_reg_data_t v;

            `uvm_info("TEST", "=== T1 RAL 基本读写与 Predictor 镜像同步 ===", UVM_LOW)

            ral.key_lo.write(st, 32'hDEADBEEF);
            if (st != UVM_IS_OK) begin n_err++; `uvm_error("TEST", "T1 key_lo 写失败") end
            ral.key_lo.read(st, v);
            if (v !== 32'hDEADBEEF || ral.key_lo.get_mirrored_value() !== 32'hDEADBEEF) begin
                n_err++;
                `uvm_error("TEST", $sformatf("T1 key_lo 读回=0x%08h mirrored=0x%08h", v, ral.key_lo.get_mirrored_value()))
            end else n_pass++;

            // 经便捷任务写整个 64 位密钥，并等待 16 拍子密钥计算完成
            ral.write_key(64'h0123456789ABCDEF);
            wait_key_ready();

            ral.key_lo.read(st, v);
            if (v !== 32'h89ABCDEF) begin
                n_err++; `uvm_error("TEST", $sformatf("T1 密钥低字 0x%08h != 0x89ABCDEF", v))
            end else n_pass++;

            ral.key_hi.read(st, v);
            if (v !== 32'h01234567) begin
                n_err++; `uvm_error("TEST", $sformatf("T1 密钥高字 0x%08h != 0x01234567", v))
            end else n_pass++;

            // CTRL 位字段
            ral.ctrl.write(st, 32'h2);   // MODE=0, ENABLE=1
            ral.ctrl.read(st, v);
            if (v[1:0] !== 2'b10) begin
                n_err++; `uvm_error("TEST", $sformatf("T1 CTRL=0x%08h, 期望 2'b10", v))
            end else n_pass++;

            // REKEY_GUARD
            ral.guard.write(st, 32'h1);
            ral.guard.read(st, v);
            if (v[0] !== 1'b1) begin n_err++; `uvm_error("TEST", "T1 guard 读回不为 1") end
            else n_pass++;
            ral.guard.write(st, 32'h0);
        endtask

        // T2：只读寄存器保护（直接通过总线向 STATUS 写入全 1，验证 RO 寄存器不被篡改且 mirror 一致）
        task test_ral_ro();
            uvm_status_e   st;
            uvm_reg_data_t v_before, v_after;
            axil_base_seq  raw_seq;
            `uvm_info("TEST", "=== T2 RAL 只读寄存器硬件保护校验 ===", UVM_LOW)

            ral.status.read(st, v_before);
            raw_seq = axil_base_seq::type_id::create("raw_ro_wr");
            // 绕过 RAL 前置拦截直接发总线写向 RO 地址 0x0C，检验硬件只读属性
            begin
                axil_seq_item it = axil_seq_item::type_id::create("ro_wr_item");
                it.op = AXIL_WRITE; it.addr = 32'h0C; it.wdata = 32'hFFFF_FFFF; it.wstrb = 4'hF;
                raw_seq.start_item(it, -1, env.axil_agent_h.sqr);
                raw_seq.finish_item(it);
            end
            ral.status.read(st, v_after);
            if (v_after !== v_before) begin
                n_err++;
                `uvm_error("TEST", $sformatf("T2 RO STATUS 被非法写改变: before=0x%08h after=0x%08h", v_before, v_after))
            end else n_pass++;
        endtask

        // T3：mirror + update
        task test_ral_mirror();
            uvm_status_e st;
            `uvm_info("TEST", "=== T3 RAL mirror/update ===", UVM_LOW)

            ral.key_lo.set(32'hA5A5A5A5);
            ral.key_lo.update(st);
            if (st != UVM_IS_OK) begin n_err++; `uvm_error("TEST", "T3 update 失败") end
            ral.key_lo.mirror(st, UVM_CHECK);
            if (st != UVM_IS_OK) begin
                n_err++; `uvm_error("TEST", "T3 mirror(UVM_CHECK) 发现不一致")
            end else n_pass++;
        endtask

        // T5：factory override 生效性检查
        task test_factory_override();
            axil_seq_item it;
            `uvm_info("TEST", "=== T5 factory override ===", UVM_LOW)
            it = axil_seq_item::type_id::create("probe");
            if (it.get_type_name() == "axil_seq_item_dbg") n_pass++;
            else begin
                n_err++;
                `uvm_error("TEST", $sformatf("T5 override 未生效，实际类型 %s", it.get_type_name()))
            end
        endtask

        task main_phase(uvm_phase phase);
            des_cfg_then_data_vseq vseq;
            phase.raise_objection(this);
            n_pass = 0; n_err = 0;

            wait (cfg.rst_done == 1'b1);
            repeat (4) @(posedge env.cov.vif.clk);

            test_factory_override();
            test_ral_basic();
            test_ral_ro();
            test_ral_mirror();

            // T4 + T6：virtual sequence 跑满 58 笔数据面 + 随机反压 + 在途换钥保护
            vseq = des_cfg_then_data_vseq::type_id::create("vseq");
            vseq.start(env.vseqr);
            if (vseq.rekey_guard_checks == 3) n_pass += 3;
            else begin
                n_err++;
                `uvm_error("TEST", $sformatf("在途换钥保护检查数不足: %0d/3", vseq.rekey_guard_checks))
            end

            phase.drop_objection(this);
        endtask

        function void report_phase(uvm_phase phase);
            uvm_report_server srv = uvm_report_server::get_server();
            bit ok = (n_err == 0) &&
                     env.sb.pass() &&
                     env.cov.pass() &&
                     env.cov.gap_pass() &&
                     (srv.get_severity_count(UVM_ERROR) == 0) &&
                     (srv.get_severity_count(UVM_FATAL) == 0);

            `uvm_info("TEST", $sformatf("SoC 汇总: ral_checks=%0d err=%0d scb=%0d/%0d cov=%0.2f%%",
                      n_pass, n_err, env.sb.n_push, env.sb.n_cmp, env.cov.get_coverage()), UVM_LOW)
            if (ok)
                $display("\n**** SOC RAL TEST PASS : %0d ral_checks, %0d/%0d beats, cov=%0.2f%% ****",
                         n_pass, env.sb.n_push, env.sb.n_cmp, env.cov.get_coverage());
            else
                $display("\n**** SOC RAL TEST FAIL : err=%0d push=%0d cmp=%0d cov=%0.2f%% ****",
                         n_err, env.sb.n_push, env.sb.n_cmp, env.cov.get_coverage());
        endfunction
    endclass

    // ---------------- 带 factory override 的变体 ----------------
    class des_soc_override_test extends des_soc_reg_test;
        `uvm_component_utils(des_soc_override_test)

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            axil_seq_item::type_id::set_type_override(axil_seq_item_dbg::get_type());
            super.build_phase(phase);
        endfunction
    endclass

endpackage
