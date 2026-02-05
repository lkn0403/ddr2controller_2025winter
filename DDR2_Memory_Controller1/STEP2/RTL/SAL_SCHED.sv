`include "TIME_SCALE.svh"
`include "SAL_DDR_PARAMS.svh"

module SAL_SCHED //FCFS2
#(
    parameter   bk_cnt      = 4,
    parameter   AGE_WIDTH   = 6,
    parameter   AGE_TH      = 48
)
(
    // clock & reset
    input                       clk,
    input                       rst_n,

    TIMING_IF.MON               timing_if,

    // requests from bank controllers
    BK_CTRL_IF.SCHED            bk_if,
    
    SCHED_IF.SCHED              sched_if
);

    localparam  BK_IDX_W        = (bk_cnt > 1) ? $clog2(bk_cnt) : 1;

    typedef enum logic [2:0] {
        CMD_NONE,
        CMD_REF,
        CMD_RD,
        CMD_WR,
        CMD_PRE,
        CMD_ACT
    } cmd_t;

    logic [BK_IDX_W-1:0]        rr_ptr, rr_ptr_n;

    logic                       rrd_met;
    logic                       ccd_met;
    logic                       wtr_met;
    logic                       rtw_met;
    logic                       burst_met;

    logic                       issue_act;
    logic                       issue_rd;
    logic                       issue_wr;
    logic                       issue_pre;
    logic                       issue_ref;
    logic                       issue_any;

    cmd_t                       cmd_sel;
    logic [BK_IDX_W-1:0]        sel_idx;
    logic                       sel_valid;

    logic [bk_cnt-1:0]          cand_ref;
    logic [bk_cnt-1:0]          cand_col;
    logic [bk_cnt-1:0]          cand_rd;
    logic [bk_cnt-1:0]          cand_wr;
    logic [bk_cnt-1:0]          cand_pre;
    logic [bk_cnt-1:0]          cand_act;

    logic [bk_cnt-1:0]          pending;
    logic [bk_cnt-1:0]          age_hit;
    logic [bk_cnt-1:0]          age_hit_noncol;
    logic [bk_cnt-1:0]          gnt_pulse;
    logic [AGE_WIDTH-1:0]       age_cnt [bk_cnt-1:0];

    // Global timing counters
    SAL_TIMING_CNTR #(.CNTR_WIDTH(`T_RRD_WIDTH)) u_rrd_timer (
        .clk           (clk),
        .rst_n         (rst_n),
        .reset_cmd_i   (issue_act),
        .reset_value_i (timing_if.t_rrd_m1),
        .is_zero_o     (rrd_met)
    );

    SAL_TIMING_CNTR #(.CNTR_WIDTH(`T_CCD_WIDTH)) u_ccd_timer (
        .clk           (clk),
        .rst_n         (rst_n),
        .reset_cmd_i   (issue_rd | issue_wr),
        .reset_value_i (timing_if.t_ccd_m1),
        .is_zero_o     (ccd_met)
    );

    SAL_TIMING_CNTR #(.CNTR_WIDTH(`T_WTR_WIDTH)) u_wtr_timer (
        .clk           (clk),
        .rst_n         (rst_n),
        .reset_cmd_i   (issue_wr),
        .reset_value_i (timing_if.t_wtr_m1),
        .is_zero_o     (wtr_met)
    );

    SAL_TIMING_CNTR #(.CNTR_WIDTH(`T_RTW_WIDTH)) u_rtw_timer (
        .clk           (clk),
        .rst_n         (rst_n),
        .reset_cmd_i   (issue_rd),
        .reset_value_i (timing_if.t_rtw_m1),
        .is_zero_o     (rtw_met)
    );

    SAL_TIMING_CNTR #(.CNTR_WIDTH(`BURST_CYCLE_WIDTH)) u_burst_timer (
        .clk           (clk),
        .rst_n         (rst_n),
        .reset_cmd_i   (issue_rd | issue_wr),
        .reset_value_i (timing_if.burst_cycle_m2),
        .is_zero_o     (burst_met)
    );

    // Aging counters
    integer ai;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (ai=0; ai<bk_cnt; ai=ai+1)
                age_cnt[ai] <= 'd0;
        end
        else begin
            for (ai=0; ai<bk_cnt; ai=ai+1) begin
                if (pending[ai]) begin
                    if (gnt_pulse[ai])
                        age_cnt[ai] <= 'd0;
                    else if (age_cnt[ai] != {AGE_WIDTH{1'b1}})
                        age_cnt[ai] <= age_cnt[ai] + 'd1;
                    else
                        age_cnt[ai] <= age_cnt[ai];
                end
                else begin
                    age_cnt[ai] <= 'd0;
                end
            end
        end
    end

    // Round-robin pointer update (used for aging tie-break)
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            rr_ptr <= 'd0;
        else
            rr_ptr <= rr_ptr_n;
    end

    always_comb begin
        rr_ptr_n = rr_ptr;
        if (issue_any) begin
            if (sel_idx == bk_cnt-1)
                rr_ptr_n = 'd0;
            else
                rr_ptr_n = sel_idx + 'd1;
        end
    end

    // Arbitration and output generation
    integer i;
    integer idx;
    logic [AGE_WIDTH-1:0] max_age;
    logic max_age_valid;
    always_comb begin
        // defaults
        for (i=0; i<bk_cnt; i=i+1) begin
            bk_if.gnts[i].act_gnt = 1'b0;
            bk_if.gnts[i].rd_gnt  = 1'b0;
            bk_if.gnts[i].wr_gnt  = 1'b0;
            bk_if.gnts[i].pre_gnt = 1'b0;
            bk_if.gnts[i].ref_gnt = 1'b0;
        end

        sched_if.act_gnt   = 1'b0;
        sched_if.rd_gnt    = 1'b0;
        sched_if.wr_gnt    = 1'b0;
        sched_if.pre_gnt   = 1'b0;
        sched_if.ref_gnt   = 1'b0;
        sched_if.ba        = 'd0;
        sched_if.ra        = 'd0;
        sched_if.ca        = 'd0;
        sched_if.id        = 'd0;
        sched_if.len       = 'd0;

        issue_act          = 1'b0;
        issue_rd           = 1'b0;
        issue_wr           = 1'b0;
        issue_pre          = 1'b0;
        issue_ref          = 1'b0;
        issue_any          = 1'b0;

        cmd_sel            = CMD_NONE;
        sel_idx            = 'd0;
        sel_valid          = 1'b0;

        for (i=0; i<bk_cnt; i=i+1)
            gnt_pulse[i] = 1'b0;

        // candidate generation
        for (i=0; i<bk_cnt; i=i+1) begin
            cand_ref[i] = bk_if.reqs[i].ref_req;
            cand_pre[i] = bk_if.reqs[i].pre_req;
            cand_act[i] = bk_if.reqs[i].act_req & rrd_met;
            cand_rd[i]  = bk_if.reqs[i].rd_req & ccd_met & wtr_met & burst_met;
            cand_wr[i]  = bk_if.reqs[i].wr_req & ccd_met & rtw_met & burst_met;
            cand_col[i] = cand_rd[i] | cand_wr[i];
            pending[i]  = bk_if.reqs[i].ref_req | bk_if.reqs[i].pre_req |
                          bk_if.reqs[i].act_req | bk_if.reqs[i].rd_req |
                          bk_if.reqs[i].wr_req;
            age_hit[i]  = (cand_ref[i] | cand_col[i] | cand_pre[i] | cand_act[i]) &
                          (age_cnt[i] >= AGE_TH[AGE_WIDTH-1:0]);
            age_hit_noncol[i] = age_hit[i] & (cand_pre[i] | cand_act[i]);
        end

        // aging override: only for PRE/ACT, and only when no REF/COL is pending
        max_age_valid = 1'b0;
        max_age       = 'd0;
        if ((|cand_ref) || (|cand_col)) begin
            max_age_valid = 1'b0;
        end
        else begin
            for (i=0; i<bk_cnt; i=i+1) begin
                if (age_hit_noncol[i]) begin
                    if (!max_age_valid || (age_cnt[i] > max_age)) begin
                        max_age_valid = 1'b1;
                        max_age       = age_cnt[i];
                    end
                end
            end
        end

        if (max_age_valid) begin
            for (i=0; i<bk_cnt; i=i+1) begin
                if (!sel_valid) begin
                    logic [BK_IDX_W:0] sum;
                    sum = rr_ptr + i[BK_IDX_W-1:0];
                    if (sum >= bk_cnt[BK_IDX_W:0])
                        sum = sum - bk_cnt[BK_IDX_W:0];
                    idx = sum[BK_IDX_W-1:0];
                    if (age_hit_noncol[idx] && (age_cnt[idx] == max_age)) begin
                        sel_valid = 1'b1;
                        sel_idx   = idx[BK_IDX_W-1:0];
                        if (cand_pre[idx])
                            cmd_sel = CMD_PRE;
                        else
                            cmd_sel = CMD_ACT;
                    end
                end
            end
        end
        else begin
            // priority: REF > COL(RD/WR) > PRE > ACT
            if (|cand_ref) begin
                for (i=0; i<bk_cnt; i=i+1) begin
                    if (!sel_valid && cand_ref[i]) begin
                        sel_valid = 1'b1;
                        sel_idx   = i[BK_IDX_W-1:0];
                        cmd_sel   = CMD_REF;
                    end
                end
            end
            else if (|cand_col) begin
                for (i=0; i<bk_cnt; i=i+1) begin
                    if (!sel_valid && cand_col[i]) begin
                        sel_valid = 1'b1;
                        sel_idx   = i[BK_IDX_W-1:0];
                        if (cand_rd[i])
                            cmd_sel = CMD_RD;
                        else
                            cmd_sel = CMD_WR;
                    end
                end
            end
            else if (|cand_pre) begin
                for (i=0; i<bk_cnt; i=i+1) begin
                    if (!sel_valid && cand_pre[i]) begin
                        sel_valid = 1'b1;
                        sel_idx   = i[BK_IDX_W-1:0];
                        cmd_sel   = CMD_PRE;
                    end
                end
            end
            else if (|cand_act) begin
                for (i=0; i<bk_cnt; i=i+1) begin
                    if (!sel_valid && cand_act[i]) begin
                        sel_valid = 1'b1;
                        sel_idx   = i[BK_IDX_W-1:0];
                        cmd_sel   = CMD_ACT;
                    end
                end
            end
        end

        if (sel_valid) begin
            sched_if.ba      = bk_if.reqs[sel_idx].ba;
            sched_if.ra      = bk_if.reqs[sel_idx].ra;
            sched_if.ca      = bk_if.reqs[sel_idx].ca;
            sched_if.id      = bk_if.reqs[sel_idx].id;
            sched_if.len     = bk_if.reqs[sel_idx].len;
        end

        case (cmd_sel)
            CMD_REF: begin
                issue_ref                   = sel_valid;
                sched_if.ref_gnt            = sel_valid;
                bk_if.gnts[sel_idx].ref_gnt = sel_valid;
                gnt_pulse[sel_idx]          = sel_valid;
            end
            CMD_RD: begin
                issue_rd                    = sel_valid;
                sched_if.rd_gnt             = sel_valid;
                bk_if.gnts[sel_idx].rd_gnt  = sel_valid;
                gnt_pulse[sel_idx]          = sel_valid;
            end
            CMD_WR: begin
                issue_wr                    = sel_valid;
                sched_if.wr_gnt             = sel_valid;
                bk_if.gnts[sel_idx].wr_gnt  = sel_valid;
                gnt_pulse[sel_idx]          = sel_valid;
            end
            CMD_PRE: begin
                issue_pre                   = sel_valid;
                sched_if.pre_gnt            = sel_valid;
                bk_if.gnts[sel_idx].pre_gnt = sel_valid;
                gnt_pulse[sel_idx]          = sel_valid;
            end
            CMD_ACT: begin
                issue_act                   = sel_valid;
                sched_if.act_gnt            = sel_valid;
                bk_if.gnts[sel_idx].act_gnt = sel_valid;
                gnt_pulse[sel_idx]          = sel_valid;
            end
            default: begin
                // no issue
            end
        endcase

        issue_any = issue_ref | issue_rd | issue_wr | issue_pre | issue_act;
    end

endmodule // SAL_SCHED_FCFS2
