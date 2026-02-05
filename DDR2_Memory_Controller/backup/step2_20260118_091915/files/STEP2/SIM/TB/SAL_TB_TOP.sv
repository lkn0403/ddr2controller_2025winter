`include "TIME_SCALE.svh"
`include "SAL_DDR_PARAMS.svh"

module SAL_TB_TOP;

    logic                       clk;
    logic                       rst_n;

    // clock generation
    initial begin
        clk = 1'b0;
        forever #(`CLK_PERIOD/2) clk = ~clk;
    end

    // reset generation (active low)
    initial begin
        rst_n = 1'b0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
    end

    APB_IF          apb_if      (.clk(clk), .rst_n(rst_n));
    AXI_A_IF        axi_ar_if   (.clk(clk), .rst_n(rst_n));
    AXI_R_IF        axi_r_if    (.clk(clk), .rst_n(rst_n));
    AXI_A_IF        axi_aw_if   (.clk(clk), .rst_n(rst_n));
    AXI_W_IF        axi_w_if    (.clk(clk), .rst_n(rst_n));
    AXI_B_IF        axi_b_if    (.clk(clk), .rst_n(rst_n));

    DFI_CTRL_IF     dfi_ctrl_if (.clk(clk), .rst_n(rst_n));
    DFI_WR_IF       dfi_wr_if   (.clk(clk), .rst_n(rst_n));
    DFI_RD_IF       dfi_rd_if   (.clk(clk), .rst_n(rst_n));

    DDR_IF          ddr_if      ();

    // DFI read data monitor to see whether corruption originates inside DDRPHY
    always @(posedge clk) begin
        if (dfi_rd_if.rddata_valid) begin
            $display("[%0t] DFI rddata_valid=1 rddata=%h", $time, dfi_rd_if.rddata);
        end
    end

    SAL_DDR_CTRL u_dram_ctrl (
        .clk            (clk),
        .rst_n          (rst_n),

        .apb_if         (apb_if),

        .axi_ar_if      (axi_ar_if),
        .axi_aw_if      (axi_aw_if),
        .axi_w_if       (axi_w_if),
        .axi_b_if       (axi_b_if),
        .axi_r_if       (axi_r_if),

        .dfi_ctrl_if    (dfi_ctrl_if),
        .dfi_wr_if      (dfi_wr_if),
        .dfi_rd_if      (dfi_rd_if)
    );

    DDRPHY u_ddrphy (
        .clk            (clk),
        .rst_n          (rst_n),

        .dfi_ctrl_if    (dfi_ctrl_if),
        .dfi_wr_if      (dfi_wr_if),
        .dfi_rd_if      (dfi_rd_if),

        .ddr_if         (ddr_if)
    );

    ddr2_dimm u_rank0 (
        .ddr_if         (ddr_if),
        .cs_n           (ddr_if.cs_n[0])
    );

    ddr2_dimm u_rank1 (
        .ddr_if         (ddr_if),
        .cs_n           (ddr_if.cs_n[1])
    );

    // ------------------------------------------------------------
    // Init
    // ------------------------------------------------------------
    task init();
        axi_aw_if.init();
        axi_w_if.init();
        axi_b_if.init();
        axi_ar_if.init();
        axi_r_if.init();

        @(posedge rst_n);
        repeat (250) @(posedge clk);
    endtask

    axi_id_t simple_id;
    assign simple_id = 'd0;

    // ------------------------------------------------------------
    // Model / Queues
    // ------------------------------------------------------------
    logic   [0:255]             data;
    logic   [0:255]             wdata;

    // NOTE: 32B block model (assumes you DON'T do overlapping 32B writes to different start addresses)
    logic   [0:255]             model_mem [axi_addr_t];

    // FIFO expected queue for (simple_id) outstanding reads
    logic   [0:255]             exp_q[$];
    axi_addr_t                  exp_addr_q[$];

    // per-ID expected queue for outstanding reads
    logic   [0:255]             exp_q_by_id [int][$];
    axi_addr_t                  exp_addr_q_by_id [int][$];

    // ------------------------------------------------------------
    // Debug helper: mismatch analysis
    // ------------------------------------------------------------
    task automatic analyze_read_mismatch(
        input axi_addr_t  addr,
        input logic [0:255] exp_data,
        input logic [0:255] got_data
    );
        logic [0:127] exp_b0, exp_b1;
        logic [0:127] got_b0, got_b1;

        bit shift_right64;
        bit shift_left64;
        bit swap_128;
        bit swap64_b0;
        bit swap64_b1;

        exp_b0 = exp_data[0:127];
        exp_b1 = exp_data[128:255];
        got_b0 = got_data[0:127];
        got_b1 = got_data[128:255];

        $display("Read data mismatch @0x%08h", addr);
        $display("  expected(256b): %h", exp_data);
        $display("  received(256b): %h", got_data);
        $display("  expected beat0(128b): %h", exp_b0);
        $display("  expected beat1(128b): %h", exp_b1);
        $display("  received beat0(128b): %h", got_b0);
        $display("  received beat1(128b): %h", got_b1);

        if ($isunknown(got_data)) begin
            $display("  NOTE: received data contains X/Z (isunknown=1)");
            if ($isunknown(got_data[0:63]))   $display("    - MSB 64b (bits [0:63]) contains X/Z");
            if ($isunknown(got_data[64:127])) $display("    - bits [64:127] contains X/Z");
            if ($isunknown(got_data[128:191]))$display("    - bits [128:191] contains X/Z");
            if ($isunknown(got_data[192:255]))$display("    - LSB 64b (bits [192:255]) contains X/Z");
        end

        // Pattern checks (use 4-state compare)
        shift_right64 = (got_data[64:255] === exp_data[0:191]);   // got = {??64, exp[0:191]}
        shift_left64  = (got_data[0:191]  === exp_data[64:255]);  // got = {exp[64:255], ??64}
        swap_128      = (got_data[0:127]  === exp_data[128:255]) &&
                        (got_data[128:255]=== exp_data[0:127]);

        swap64_b0     = (got_data[0:63]   === exp_data[64:127]) &&
                        (got_data[64:127] === exp_data[0:63]);

        swap64_b1     = (got_data[128:191]=== exp_data[192:255]) &&
                        (got_data[192:255]=== exp_data[128:191]);

        if (shift_right64) begin
            $display("  HINT: received[64:255] matches expected[0:191] (256b shifted by +64b, last 64b missing).");
            $display("        Very likely: (a) read address is effectively -8B, OR (b) 64b->128b packing slipped by one 64b.");
        end
        if (shift_left64) begin
            $display("  HINT: received[0:191] matches expected[64:255] (256b shifted by -64b, first 64b missing).");
        end
        if (swap_128) begin
            $display("  HINT: 128b beats look swapped (beat0<->beat1).");
        end
        if (swap64_b0 || swap64_b1) begin
            $display("  HINT: 64b halves swapped inside a 128b beat (DDR64->AXI128 packing / lane ordering suspect).");
        end
    endtask

    // ------------------------------------------------------------
    // Write 32B (2 beats of 128b)
    // ------------------------------------------------------------
    task automatic write32B (
        input   axi_addr_t          addr,
        input   logic [0:255]        data_in
    );
        axi_id_t                    rid;
        axi_resp_t                  rresp;

        fork
            begin
                axi_aw_if.send(simple_id, addr, 'd1, `AXI_SIZE_128, `AXI_BURST_INCR);
            end
            begin
                axi_w_if.send(simple_id, data_in[0:127],   16'hFFFF, 1'b0);
                axi_w_if.send(simple_id, data_in[128:255], 16'hFFFF, 1'b1);
            end
        join

        axi_b_if.recv(rid, rresp);

        if (rid!==simple_id) begin
            $display("ID mismatch (expected: %d, received: %d)", simple_id, rid);
            $finish;
        end
        if (rresp!==2'b00) begin
            $display("Non-OK response (received: %d)", rresp);
            $finish;
        end

        model_mem[addr] = data_in;
    endtask

    // ------------------------------------------------------------
    // Read 32B (2 beats) + model check (simple_id only)
    // ------------------------------------------------------------
    task automatic read32B(
        input   axi_addr_t          addr,
        output  logic [0:255]        data_out
    );
        axi_id_t                    rid0, rid1;
        axi_resp_t                  rresp;
        logic                       rlast;
        logic [0:127]               beat0, beat1;

        axi_ar_if.send(simple_id, addr, 'd1, `AXI_SIZE_128, `AXI_BURST_INCR);

        axi_r_if.recv(rid0, beat0, rresp, rlast);
        if (rlast!==1'b0) begin $display("RLAST mismatch (expected: %d, received: %d)", 0, rlast); $finish; end
        if (rid0!==simple_id) begin $display("ID mismatch (expected: %d, received: %d)", simple_id, rid0); $finish; end
        if (rresp!==2'b00) begin $display("Non-OK response (received: %d)", rresp); $finish; end

        axi_r_if.recv(rid1, beat1, rresp, rlast);
        if (rlast!==1'b1) begin $display("RLAST mismatch (expected: %d, received: %d)", 1, rlast); $finish; end
        if (rid1!==simple_id) begin $display("ID mismatch (expected: %d, received: %d)", simple_id, rid1); $finish; end
        if (rresp!==2'b00) begin $display("Non-OK response (received: %d)", rresp); $finish; end

        // Burst RID stability (should never change within the burst)
        if (rid1 !== rid0) begin
            $display("RID mismatch within burst (first=%0d second=%0d)", rid0, rid1);
            $finish;
        end

        data_out[0:127]   = beat0;
        data_out[128:255] = beat1;

        // Stronger: if RVALID data contains Z/X, flag it (usually indicates undriven/packing bug)
        if ($isunknown(data_out)) begin
            $display("RDATA contains X/Z at addr 0x%08h (this is a DUT/data-path issue)", addr);
        end

        // Model check if exists
        if (model_mem.exists(addr) && (data_out !== model_mem[addr])) begin
            analyze_read_mismatch(addr, model_mem[addr], data_out);
            $finish;
        end
    endtask

    task automatic read32B_check(
        input   axi_addr_t          addr,
        input   logic [0:255]        exp_data
    );
        logic [0:255] rd_data;
        read32B(addr, rd_data);
        if (rd_data !== exp_data) begin
            analyze_read_mismatch(addr, exp_data, rd_data);
            $finish;
        end
    endtask

    // ------------------------------------------------------------
    // Issue/Collect for simple_id ordering check (FIFO)
    // ------------------------------------------------------------
    task automatic read32B_issue(
        input   axi_addr_t          addr
    );
        if (!model_mem.exists(addr)) begin
            $display("Read request without expected data @0x%08h", addr);
            $finish;
        end
        exp_q.push_back(model_mem[addr]);
        exp_addr_q.push_back(addr);
        axi_ar_if.send(simple_id, addr, 'd1, `AXI_SIZE_128, `AXI_BURST_INCR);
    endtask

    task automatic read32B_collect_check();
        axi_id_t                    rid0, rid1;
        axi_resp_t                  rresp;
        logic                       rlast;
        logic   [0:255]             rd_data;
        logic   [0:255]             exp_data;
        axi_addr_t                  exp_addr;
        logic   [0:127]             beat0, beat1;
        int                         oo_idx;

        axi_r_if.recv(rid0, beat0, rresp, rlast);
        if (rlast!==1'b0) begin $display("RLAST mismatch (expected: %d, received: %d)", 0, rlast); $finish; end
        if (rid0!==simple_id) begin $display("ID mismatch (expected: %d, received: %d)", simple_id, rid0); $finish; end
        if (rresp!==2'b00) begin $display("Non-OK response (received: %d)", rresp); $finish; end

        axi_r_if.recv(rid1, beat1, rresp, rlast);
        if (rlast!==1'b1) begin $display("RLAST mismatch (expected: %d, received: %d)", 1, rlast); $finish; end
        if (rid1!==simple_id) begin $display("ID mismatch (expected: %d, received: %d)", simple_id, rid1); $finish; end
        if (rresp!==2'b00) begin $display("Non-OK response (received: %d)", rresp); $finish; end
        if (rid1 !== rid0) begin
            $display("RID mismatch within burst (first=%0d second=%0d)", rid0, rid1);
            $finish;
        end

        rd_data[0:127]   = beat0;
        rd_data[128:255] = beat1;

        if (exp_q.size() == 0) begin
            $display("Unexpected read response (no pending request)");
            $finish;
        end

        exp_data = exp_q.pop_front();
        exp_addr = exp_addr_q.pop_front();

        if (rd_data !== exp_data) begin
            oo_idx = -1;
            for (int i = 0; i < exp_q.size(); i++) begin
                if (rd_data === exp_q[i]) begin
                    oo_idx = i;
                end
            end
            if (oo_idx >= 0) begin
                $display("Out-of-order response detected");
                $display("  expected addr: 0x%08h", exp_addr);
                $display("  returned addr: 0x%08h", exp_addr_q[oo_idx]);
            end else begin
                analyze_read_mismatch(exp_addr, exp_data, rd_data);
            end
            $finish;
        end
    endtask

    // ------------------------------------------------------------
    // Issue/Collect for multi-ID ordering check (per-ID FIFO)
    // ------------------------------------------------------------
    task automatic read32B_issue_id(
        input   axi_id_t            id,
        input   axi_addr_t          addr
    );
        int unsigned                id_key;
        if (!model_mem.exists(addr)) begin
            $display("Read request without expected data @0x%08h", addr);
            $finish;
        end
        id_key = id;
        exp_q_by_id[id_key].push_back(model_mem[addr]);
        exp_addr_q_by_id[id_key].push_back(addr);
        axi_ar_if.send(id, addr, 'd1, `AXI_SIZE_128, `AXI_BURST_INCR);
    endtask

    task automatic read32B_collect_check_id();
        axi_id_t                    rid_first;
        axi_id_t                    rid_second;
        axi_resp_t                  rresp;
        logic                       rlast;
        logic   [0:255]             rd_data;
        logic   [0:255]             exp_data;
        axi_addr_t                  exp_addr;
        int unsigned                id_key;
        logic   [0:127]             beat0, beat1;
        int                         oo_idx;

        axi_r_if.recv(rid_first, beat0, rresp, rlast);
        if (rlast!==1'b0) begin $display("RLAST mismatch (expected: %d, received: %d)", 0, rlast); $finish; end
        if (rresp!==2'b00) begin $display("Non-OK response (received: %d)", rresp); $finish; end

        axi_r_if.recv(rid_second, beat1, rresp, rlast);
        if (rlast!==1'b1) begin $display("RLAST mismatch (expected: %d, received: %d)", 1, rlast); $finish; end
        if (rresp!==2'b00) begin $display("Non-OK response (received: %d)", rresp); $finish; end

        // RID stable within burst
        if (rid_second !== rid_first) begin
            $display("RID mismatch within burst (first=%0d second=%0d)", rid_first, rid_second);
            $finish;
        end

        rd_data[0:127]   = beat0;
        rd_data[128:255] = beat1;

        id_key = rid_first;

        if (!exp_q_by_id.exists(id_key) || (exp_q_by_id[id_key].size() == 0)) begin
            $display("Unexpected read response (no pending request) id=%0d", rid_first);
            $finish;
        end

        exp_data = exp_q_by_id[id_key].pop_front();
        exp_addr = exp_addr_q_by_id[id_key].pop_front();

        if (rd_data !== exp_data) begin
            oo_idx = -1;
            for (int i = 0; i < exp_q_by_id[id_key].size(); i++) begin
                if (rd_data === exp_q_by_id[id_key][i]) begin
                    oo_idx = i;
                end
            end
            if (oo_idx >= 0) begin
                $display("Out-of-order response detected within ID %0d", rid_first);
                $display("  expected addr: 0x%08h", exp_addr);
                $display("  returned addr: 0x%08h", exp_addr_q_by_id[id_key][oo_idx]);
                $display("  expected(256b): %h", exp_data);
                $display("  received(256b): %h", rd_data);
            end else begin
                analyze_read_mismatch(exp_addr, exp_data, rd_data);
            end
            $finish;
        end
    endtask

    // ------------------------------------------------------------
    // Test Sequence
    // ------------------------------------------------------------
    initial begin
        init();

        wdata = 256'h1111_1111_2222_2222_3333_3333_4444_4444_5555_5555_6666_6666_7777_7777_8888_8888;

        // Optional guard (helps reveal "-8B read" bug: ZZZZ prefix may become DEAD_BEEF)
        // Guard covers 0x1FF8..0x1FFF region inside 0x1FE0..0x1FFF block without touching 0x2000 block.
        write32B('h1FE0, {8{32'hDEAD_BEEF}});

        write32B('h0008, wdata); // bank 0, row 0, col 1,2,3,0
        write32B('h2000, wdata); // bank 1, row 0, col 0,1,2,3
        write32B('h4010, {8{32'h99999999}}); // bank 2, row 0, col 0~3
        write32B('h6018, {8{32'h88888888}}); // bank 3, row 0, col 0~3
        write32B('h8020, {8{32'h77777777}}); // bank 0, row 1, col 4~7
        write32B('hA028, {8{32'h11111111}}); // bank 1, row 1, col 4~7

        read32B('h0000, data);                  // (no check if not written in model_mem)
        read32B_check('h2000, wdata);           // strong check
        read32B('h2008, data);
        read32B('h2010, data);
        read32B('h2018, data);

        repeat (100) @(posedge clk);

        write32B('h4A38, {8{32'h01234567}});
        write32B('h0020, {8{32'h01234567}});
        read32B('h0000, data);
        read32B('h0008, data);
        read32B_check('h0020, {8{32'h01234567}});

        repeat (10) @(posedge clk);

        // ------------------------------------------------------------
        // Edge-case: multi-ID outstanding reads with row conflicts
        // NOTE: addresses chosen to avoid overlapping 32B blocks
        // ------------------------------------------------------------
        write32B('h0000, {8{32'hAAAA0001}}); // bank 0, row 0
        write32B('h0020, {8{32'hAAAA0002}}); // bank 0, row 0 (next 32B block)
        write32B('h8020, {8{32'hAAAA1001}}); // bank 0, row 1

        write32B('h2000, {8{32'hBBBB0001}}); // bank 1, row 0
        write32B('h2020, {8{32'hBBBB0002}}); // bank 1, row 0 (next 32B block)
        write32B('hA028, {8{32'hBBBB1001}}); // bank 1, row 1

        // Limit outstanding reads to avoid FIFO overflow
        read32B_issue_id('d0, 'h0000);
        read32B_issue_id('d1, 'h2000);
        read32B_collect_check_id();
        read32B_collect_check_id();

        read32B_issue_id('d0, 'h8020);
        read32B_issue_id('d1, 'hA028);
        read32B_collect_check_id();
        read32B_collect_check_id();

        read32B_issue_id('d0, 'h0020);
        read32B_issue_id('d1, 'h2020);
        read32B_collect_check_id();
        read32B_collect_check_id();

        $display("Succeed!");
        $finish;
    end

endmodule // SAL_TB_TOP
