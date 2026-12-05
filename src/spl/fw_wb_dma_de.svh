// The data engine (dma-plan.md §3, "The engine"): one ``run()`` that moves
// one chunk per command, word by word, as the reference's wb_dma_de does
// (READ from the source, WRITE to the destination, UPDATE the channel).
//
// This class holds the engine's types only; the engine's run() is
// fw_wb_dma_bridge::run(), with its crossings (de_cmds, de_reqN, ...).
// The engine is task code. The bridge (fw_wb_dma_bridge) is its sync side:
// at an edge where the engine is idle it picks a ready channel and gives
// ``cmds`` the channel's registers; ``run()`` makes the chunk's accesses
// through ``reqN``/``rspN`` (master port N; the bridge drives the pins
// from the waiting request when no access passes through, and gives the
// response at the termination, as the kit's wb_initiator does), then puts
// the channel's new size and addresses on ``upds``; the bridge writes them
// back to the register file at the edge it takes them.
//
// A chunk ends as upstream's ``done``: the size counter reaches 0 (never
// with sz_inf), or, with a chunk size, the chunk counter does. Each counter
// counts down once per word and stops at 0, so a size of 0 moves one word.
// Addresses advance only with their INC bit, and only in the bits the
// address mask (AMn, all ones without CBUF) lets through.
//
// With USE_ED (CSR[7]) and no valid pointer, the chunk first reads the
// 4-word descriptor at the pointer on master port 0 (upstream's LD_DESC1-5):
// it replaces CSR[4:1], the size and both addresses for this chunk, and the
// bridge writes it to the channel with the chunk's write-back.
//
// A command with ``wb`` set is upstream's WB state instead: one write of the
// remaining size to the current descriptor's word 0 (USE_ED, WRB and a
// forced next descriptor at UPDATE); its upd_t has only ``wb`` set.
//
// An access answered with ``err`` was aborted by the bridge (STOP or a bus
// error, upstream's dma_abort_r in READ/WRITE): the chunk ends there and its
// counters are written back as they stand; ``done`` says whether it still
// counts as a chunk end. Descriptor and WB accesses are never aborted.
// ``ack``: the access was acked (on the edge of the abort too); its address
// still advances, as upstream's adr0_inc/adr1_inc.
class fw_wb_dma_de extends fw_component;
    `fw_component_utils(fw_wb_dma_de)
    typedef wb_payloads #(32, 32)::req_t req_t;
    typedef struct packed {
        bit [31:0] dat;
        bit        err;
        bit        ack;
    } rsp_t;

    // A chunk to move: channel ``ch``'s registers at the start.
    typedef struct packed {
        bit [4:0]  ch;
        bit [8:0]  csr;          // [4] inc_src, [3] inc_dst, [2] src_sel, [1] dst_sel
        bit [8:0]  chk_sz;       // upstream's chunk counter is 9 bits
        bit        sz_inf;
        bit [11:0] tot_sz;
        bit [29:0] adr0, adr1;   // source, destination (word addresses)
        bit [29:0] am0, am1;     // the masks on the word address
        bit        fetch;        // USE_ED and no valid pointer: load a descriptor first
        bit [27:0] ptr;          // the descriptor's address [31:4]
        bit        wb;           // write wb_dat to wb_adr on master 0, nothing else
        bit [31:0] wb_adr, wb_dat;
    } cmd_t;

    // The chunk's end: what upstream's UPDATE writes back.
    typedef struct packed {
        bit [4:0]  ch;
        bit [11:0] tot_sz;
        bit [29:0] adr0, adr1;
        bit        all;          // the size counter is 0
        bit        chk0;         // the chunk counter is 0 (dma_done_all with nd)
        bit        done;         // the chunk ended (dma_done); 0 after most aborts
        bit        wb;           // the answer to a ``wb`` command
        // A descriptor was loaded (LD_DESC1-5): its fields, as upstream's
        // de_csr/de_txsz/de_adr0/de_adr1 writes and ptr_set.
        bit        fetched;
        bit [3:0]  d_csr;        // word 0 [19:16] -> CSR [4:1]
        bit        d_eol;        // word 0 [20]
        bit [11:0] d_tot_sz;     // word 0 [11:0]
        bit [29:0] d_adr0, d_adr1;   // words 1, 2
        bit [27:0] d_ptr;        // word 3 [31:4]: the next descriptor
    } upd_t;
endclass
