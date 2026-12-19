// -----------------------------------------------------------------------------
// Fault manager
//
// Latches the first fault and its code one clock edge after any fault input
// is seen, and requests the safe state. Everything stays latched until
// reset. Codes: 01 instruction mismatch, 02 data mismatch, 03 supervisor,
// 04 Ibex double fault, 05 configuration integrity, 06 MMIO replica
// disagreement. If several inputs are active in the same cycle, the
// lowest code wins.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module safety_fault_manager (
    input  wire       clk_i,
    input  wire       rst_ni,

    input  wire       dcls_instr_mismatch_i,
    input  wire       dcls_data_mismatch_i,
    input  wire       supervisor_fault_i,
    input  wire       core_a_double_fault_i,
    input  wire       core_b_double_fault_i,
    input  wire       config_integrity_fault_i,
    input  wire       mmio_replica_integrity_fault_i,

    output reg        fault_latched_o,
    output reg        instr_fault_seen_o,
    output reg        data_fault_seen_o,
    output reg        supervisor_fault_seen_o,
    output reg        core_a_double_fault_seen_o,
    output reg        core_b_double_fault_seen_o,
    output reg        config_integrity_fault_seen_o,
    output reg        mmio_replica_integrity_fault_seen_o,
    output reg  [7:0] fault_code_o,
    output wire       safe_state_req_o
);

  localparam [7:0] FAULT_NONE       = 8'h00;
  localparam [7:0] FAULT_INSTR      = 8'h01;
  localparam [7:0] FAULT_DATA       = 8'h02;
  localparam [7:0] FAULT_SUPERVISOR = 8'h03;
  localparam [7:0] FAULT_IBEX_DOUBLE = 8'h04;
  localparam [7:0] FAULT_CONFIG_INTEGRITY = 8'h05;
  localparam [7:0] FAULT_MMIO_REPLICA_INTEGRITY = 8'h06;

  // The per-source flags are sticky independently of the code priority.
  always @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      fault_latched_o <= 1'b0;
      instr_fault_seen_o <= 1'b0;
      data_fault_seen_o <= 1'b0;
      supervisor_fault_seen_o <= 1'b0;
      core_a_double_fault_seen_o <= 1'b0;
      core_b_double_fault_seen_o <= 1'b0;
      config_integrity_fault_seen_o <= 1'b0;
      mmio_replica_integrity_fault_seen_o <= 1'b0;
      fault_code_o <= FAULT_NONE;
    end else begin
      if (dcls_instr_mismatch_i || dcls_data_mismatch_i ||
          supervisor_fault_i || core_a_double_fault_i ||
          core_b_double_fault_i || config_integrity_fault_i ||
          mmio_replica_integrity_fault_i) begin
        fault_latched_o <= 1'b1;

        if (dcls_instr_mismatch_i)
          instr_fault_seen_o <= 1'b1;

        if (dcls_data_mismatch_i)
          data_fault_seen_o <= 1'b1;

        if (supervisor_fault_i)
          supervisor_fault_seen_o <= 1'b1;

        if (core_a_double_fault_i)
          core_a_double_fault_seen_o <= 1'b1;

        if (core_b_double_fault_i)
          core_b_double_fault_seen_o <= 1'b1;

        if (config_integrity_fault_i)
          config_integrity_fault_seen_o <= 1'b1;

        if (mmio_replica_integrity_fault_i)
          mmio_replica_integrity_fault_seen_o <= 1'b1;

        if (!fault_latched_o) begin
          if (dcls_instr_mismatch_i)
            fault_code_o <= FAULT_INSTR;
          else if (dcls_data_mismatch_i)
            fault_code_o <= FAULT_DATA;
          else if (supervisor_fault_i)
            fault_code_o <= FAULT_SUPERVISOR;
          else if (core_a_double_fault_i || core_b_double_fault_i)
            fault_code_o <= FAULT_IBEX_DOUBLE;
          else if (config_integrity_fault_i)
            fault_code_o <= FAULT_CONFIG_INTEGRITY;
          else if (mmio_replica_integrity_fault_i)
            fault_code_o <= FAULT_MMIO_REPLICA_INTEGRITY;
        end
      end
    end
  end

  assign safe_state_req_o = fault_latched_o;

endmodule
