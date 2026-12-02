// ============================================================================
// des_soc_env_pkg.sv —— 双 agent 验证环境（数据面 AXIS + 控制面 AXI4-Lite + RAL Predictor）
//
// 拓扑：
//   des_soc_env (uvm_env)
//     ├── data_agent : des_agent                        [UVM_ACTIVE] 数据面 AXI4-Stream
//     ├── axil_agent : axil_agent                       [UVM_ACTIVE] 控制面 AXI4-Lite
//     ├── vseqr      : des_virtual_sequencer            同时持有两个 sequencer 与 RAL 句柄
//     ├── predictor  : uvm_reg_predictor#(axil_seq_item) 订阅 axil_mon.ap，显式更新镜像
//     ├── sb         : des_uvm_scoreboard               数据面逐帧比对
//     └── cov        : des_uvm_coverage                 数据面握手/模式/换钥功能覆盖率
// ============================================================================
package des_soc_env_pkg;

    import uvm_pkg::*;
    import des_uvm_pkg::*;
    import des_axil_pkg::*;
    import des_ral_frontdoor_pkg::*;
    import des_ral_pkg::*;
    import des_ral_adapter_pkg::*;
    `include "uvm_macros.svh"
    `include "params.vh"

    localparam int SOC_N_STRESS = 8;

    // ---------------- 虚拟 sequencer ----------------
    class des_virtual_sequencer extends uvm_sequencer;
        `uvm_component_utils(des_virtual_sequencer)

        des_sequencer  data_sqr;
        axil_sequencer axil_sqr;
        des_reg_block  ral;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
    endclass

    // ---------------- Factory Override 派生事务 ----------------
    class axil_seq_item_dbg extends axil_seq_item;
        `uvm_object_utils(axil_seq_item_dbg)
        bit dbg_tag;
        function new(string name = "axil_seq_item_dbg");
            super.new(name);
            dbg_tag = 1'b1;
        endfunction
        function string convert2string();
            return $sformatf("[DBG] %s addr=0x%08h wdata=0x%08h rdata=0x%08h",
                             op.name(), addr, wdata, rdata);
        endfunction
    endclass

    // ---------------- SoC 双 Agent 环境 ----------------
    class des_soc_env extends uvm_env;
        `uvm_component_utils(des_soc_env)

        des_agent                         data_agent;
        axil_agent                        axil_agent_h;
        des_virtual_sequencer             vseqr;
        des_uvm_scoreboard                sb;
        des_uvm_coverage                  cov;
        des_uvm_cfg                       cfg;
        des_reg_block                     ral;
        des_ral_adapter                   adapter;
        uvm_reg_predictor#(axil_seq_item) predictor;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);

            if (!uvm_config_db#(des_uvm_cfg)::get(this, "", "cfg", cfg))
                `uvm_fatal("SOC_NOCFG", "env 拿不到 cfg")
            uvm_config_db#(des_uvm_cfg)::set(this, "*", "cfg", cfg);

            data_agent   = des_agent::type_id::create("data_agent", this);
            axil_agent_h = axil_agent::type_id::create("axil_agent", this);
            vseqr        = des_virtual_sequencer::type_id::create("vseqr", this);
            sb           = des_uvm_scoreboard::type_id::create("sb", this);
            cov          = des_uvm_coverage::type_id::create("cov", this);

            uvm_config_db#(des_uvm_scoreboard)::set(this, "*", "sb", sb);
            uvm_config_db#(des_uvm_coverage)::set(this, "*", "cov", cov);

            if (!uvm_config_db#(des_reg_block)::get(this, "", "ral", ral)) begin
                ral = des_reg_block::type_id::create("ral");
                ral.configure(null, "");
                ral.build();
            end
            uvm_config_db#(des_reg_block)::set(this, "*", "ral", ral);

            adapter   = des_ral_adapter::type_id::create("adapter");
            predictor = uvm_reg_predictor#(axil_seq_item)::type_id::create("predictor", this);
        endfunction

        function void connect_phase(uvm_phase phase);
            super.connect_phase(phase);

            // 数据面：driver 期望流 + monitor 观测流 接到 scoreboard
            data_agent.drv.ap_exp.connect(sb.exp_export);
            data_agent.mon.ap_obs.connect(sb.obs_export);

            // 虚拟 sequencer 绑定双总线 sequencer 与 RAL
            vseqr.data_sqr = data_agent.sqr;
            vseqr.axil_sqr = axil_agent_h.sqr;
            vseqr.ral      = ral;

            // RAL 标准闭环：关闭隐式 auto_predict，由独立 predictor 订阅总线 monitor 更新镜像
            ral.default_map.set_sequencer(axil_agent_h.sqr, adapter);
            if (ral.uses_frontdoor) begin
                ral.default_map.set_auto_predict(1);
            end else begin
                ral.default_map.set_auto_predict(0);
                predictor.map     = ral.default_map;
                predictor.adapter = adapter;
                axil_agent_h.mon.ap.connect(predictor.bus_in);
            end

            `uvm_info("SOC_ENV", $sformatf("RAL 闭环就绪: predictor=%s auto_predict=%0d",
                      ral.uses_frontdoor ? "bypass(frontdoor)" : "active(mon->predictor)",
                      ral.default_map.get_auto_predict()), UVM_LOW)
        endfunction

    endclass

    // ---------------- 单笔数据发送子序列（跑在 data_sqr 上） ----------------
    class des_single_beat_seq extends uvm_sequence#(des_txn);
        `uvm_object_utils(des_single_beat_seq)
        bit [63:0]   data;
        bit [63:0]   exp;
        bit          mode;
        bit [63:0]   key;
        int unsigned stage;
        des_uvm_coverage cov;

        function new(string name = "des_single_beat_seq");
            super.new(name);
        endfunction

        task body();
            des_txn t = des_txn::type_id::create("t");
            start_item(t);
            t.kind = TXN_DATA;
            t.data = data;
            t.exp  = exp;
            t.mode = mode;
            t.key  = key;
            if (!t.randomize() with { kind == TXN_DATA; })
                `uvm_fatal("SOC_SEQ", "des_txn::randomize() 失败")
            if (cov != null)
                cov.record_gap(stage, t.gap);
            finish_item(t);
        endtask
    endclass

    // ---------------- 虚拟序列：控制面 RAL 配置 + 数据面 58 笔全阶段回归 + 在途换钥拦截 ----------------
    class des_cfg_then_data_vseq extends uvm_sequence;
        `uvm_object_utils(des_cfg_then_data_vseq)
        `uvm_declare_p_sequencer(des_virtual_sequencer)

        bit [63:0] k_enc[], i_enc[], e_enc[];
        bit [63:0] k_dec[], i_dec[], e_dec[];
        des_uvm_cfg        cfg;
        des_uvm_scoreboard sb;
        des_uvm_coverage   cov;
        virtual des_if     vif;
        int unsigned       rekey_guard_checks;

        function new(string name = "des_cfg_then_data_vseq");
            super.new(name);
            rekey_guard_checks = 0;
        endfunction

        function void load_vectors();
            k_enc = new[`N_ENC]; i_enc = new[`N_ENC]; e_enc = new[`N_ENC];
            k_dec = new[`N_DEC]; i_dec = new[`N_DEC]; e_dec = new[`N_DEC];
            $readmemh("keys.mem",  k_enc);
            $readmemh("ins.mem",   i_enc);
            $readmemh("exps.mem",  e_enc);
            $readmemh("dkeys.mem", k_dec);
            $readmemh("dins.mem",  i_dec);
            $readmemh("dexps.mem", e_dec);
        endfunction

        // 经控制面 RAL 安全换钥并切换加解密模式（先排空在途数据，再轮询 KEY_READY）
        task cfg_key_and_mode(bit [63:0] k, bit enc_mode);
            uvm_status_e   st;
            uvm_reg_data_t v;
            int unsigned   wd;

            do @(posedge vif.clk); while (!sb.idle());
            // 等待 wrapper 在途计数彻底归零
            repeat (2) @(posedge vif.clk);

            // 设置模式并保持 ENABLE=1（[1]=ENABLE, [0]=MODE）
            p_sequencer.ral.ctrl.write(st, {30'h0, 1'b1, enc_mode});
            p_sequencer.ral.key_lo.write(st, k[31:0]);
            p_sequencer.ral.key_hi.write(st, k[63:32]);

            wd = 0;
            do begin
                p_sequencer.ral.status.read(st, v);
                wd++;
            end while (v[0] != 1'b1 && wd < 50);

            if (v[0] != 1'b1)
                `uvm_error("VSEQ", "换钥后等待 STATUS.KEY_READY 超时")
        endtask

        task send_beat(bit [63:0] d, bit [63:0] e, bit m, bit [63:0] k, int unsigned stg);
            des_single_beat_seq bseq = des_single_beat_seq::type_id::create("bseq");
            bseq.data  = d;
            bseq.exp   = e;
            bseq.mode  = m;
            bseq.key   = k;
            bseq.stage = stg;
            bseq.cov   = cov;
            bseq.start(p_sequencer.data_sqr);
        endtask

        task drive_block(bit [63:0] ks[], bit [63:0] is[], bit [63:0] es[],
                         bit m, int n, int unsigned stg);
            bit [63:0] cur = 'x;
            for (int i = 0; i < n; i++) begin
                if (ks[i] !== cur) begin
                    cfg_key_and_mode(ks[i], m);
                    cur = ks[i];
                end
                send_beat(is[i], es[i], m, ks[i], stg);
            end
        endtask

        task body();
            uvm_status_e   st;
            uvm_reg_data_t v;

            if (p_sequencer == null || p_sequencer.ral == null)
                `uvm_fatal("VSEQ", "virtual sequencer 或 RAL 句柄为空")
            if (!uvm_config_db#(des_uvm_cfg)::get(p_sequencer.data_sqr, "", "cfg", cfg))
                `uvm_fatal("VSEQ", "拿不到 cfg")
            if (!uvm_config_db#(des_uvm_scoreboard)::get(p_sequencer.data_sqr, "", "sb", sb))
                `uvm_fatal("VSEQ", "拿不到 sb")
            if (!uvm_config_db#(virtual des_if)::get(p_sequencer.data_sqr, "", "vif", vif))
                `uvm_fatal("VSEQ", "拿不到 vif")
            if (!uvm_config_db#(des_uvm_coverage)::get(p_sequencer.data_sqr, "", "cov", cov))
                cov = null;

            load_vectors();

            `uvm_info("VSEQ", $sformatf("=== SoC 阶段1：RAL 配置 + 加密向量（%0d 笔） ===", `N_ENC), UVM_LOW)
            cfg.rand_stall_en = 0;
            drive_block(k_enc, i_enc, e_enc, 1'b1, `N_ENC, 0);

            `uvm_info("VSEQ", $sformatf("=== SoC 阶段2：RAL 配置 + 解密向量（%0d 笔） ===", `N_DEC), UVM_LOW)
            drive_block(k_dec, i_dec, e_dec, 1'b0, `N_DEC, 1);

            `uvm_info("VSEQ", $sformatf("=== SoC 阶段3：加密 × 随机反压 + 在途换钥硬件拦截（%0d 笔） ===", SOC_N_STRESS), UVM_LOW)
            cfg_key_and_mode(k_enc[0], 1'b1);
            cfg.rand_stall_en = 1;
            cfg.force_stall   = 1;
            for (int i = 0; i < SOC_N_STRESS; i++) begin
                send_beat(i_enc[i], e_enc[i], 1'b1, k_enc[0], 2);
                // 在第 4 笔数据尚在流水线中时，经控制面注入一次非法在途换钥并检验硬件拦截
                if (i == 3 && !sb.idle()) begin
                    p_sequencer.ral.key_hi.write(st, 32'hFFFF_FFFF);
                    p_sequencer.ral.status.read(st, v);
                    if (v[3] !== 1'b1)
                        `uvm_error("VSEQ", $sformatf("在途换钥未置位 REKEY_ERR, STATUS=0x%08h", v))
                    else
                        rekey_guard_checks++;
                end
            end
            cfg.force_stall   = 0;
            cfg.rand_stall_en = 0;

            // 排空后清除 REKEY_ERR 粘滞位，并核验原密钥寄存器未被在途写篡改
            do @(posedge vif.clk); while (!sb.idle());
            p_sequencer.ral.key_hi.read(st, v);
            if (v !== k_enc[0][63:32])
                `uvm_error("VSEQ", $sformatf("在途换钥被拒但 KEY_HI 被篡改为 0x%08h", v))
            else
                rekey_guard_checks++;
            p_sequencer.ral.ctrl.write(st, 32'h7);   // CLR_ERR=1, ENABLE=1, MODE=1
            p_sequencer.ral.status.read(st, v);
            if (v[3] !== 1'b0)
                `uvm_error("VSEQ", "CTRL.CLR_ERR 未能清除 REKEY_ERR")
            else
                rekey_guard_checks++;

            `uvm_info("VSEQ", $sformatf("=== SoC 阶段4：解密 × 随机反压（%0d 笔） ===", SOC_N_STRESS), UVM_LOW)
            cfg_key_and_mode(k_dec[0], 1'b0);
            cfg.rand_stall_en = 1;
            cfg.force_stall   = 1;
            for (int i = 0; i < SOC_N_STRESS; i++)
                send_beat(i_dec[i], e_dec[i], 1'b0, k_dec[0], 3);
            cfg.force_stall   = 0;
            cfg.rand_stall_en = 0;

            // 等待全部 58 笔数据流出并完成比对
            do @(posedge vif.clk); while (!sb.idle());
            repeat (10) @(posedge vif.clk);

            `uvm_info("VSEQ", $sformatf("控制面+数据面协同回归完成，在途保护检查=%0d", rekey_guard_checks), UVM_LOW)
        endtask
    endclass

endpackage
