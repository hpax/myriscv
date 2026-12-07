<!-- Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com> -->

# Bus specification

## Address ranges

Four primary address ranges are provided, the first two of which are
optional:

- Null trap [`0`, `tcm_base`).
  - Generate a bus fault when accessed (not yet implemented).
- Tightly coupled memory (TCM) [`tcm_base`, `ram_base`).
  - Single cycle read/write memory.
  - Accessible as both instructions and data.
  - I-to-D synchronization requires a `fencei` instruction only.
- Memory (RAM) [`ram_base`, `io_base`).
  - Cacheable memory.
  - Carried over the `imem` and `dmem` buses.
  - Accessible as both instructions and data.
  - I-to-D synchronization equires a dcache flush operation
    followed by `fencei`.
  - One address bit (`car_bit`) is reserved for geographical cache
    addressing ("cache-as-ram").
    - *Additional address bits for e.g. write-through?*
- I/O [`io_base`, `-1`]
  - Not cacheable.
  - Carried over the `io` bus.
  - Accessible as data only.

## The interface buses

- The `ibus` and `dbus` buses are initiated by the core with the
  icache, dcache, and TCM as targets.

- The `dbus` also carries I/O traffic destined for the `io` bus.

  - `ibus` takes its input from the F1 stage and its output goes to
    the F2 stage.

  - `dbus` takes its input from the E stage and its output goes to the M stage.

- The `imem` and `dmem` buses are initiated by icache and dcache with
  the memory as the target, via the `mem` bus arbiter.

- The `mem` bus is a pass-through of the imem and dmem buses when
  targeting memory (RAM), controlled by the memory bus arbiter (in
  `myriscv.sv`).

- The `io` bus is a registered pass-through of the `dbus` when targeting
  I/O.

### SystemVerilog representation

`rtl/busif.sv` defines the shared `bus_if` interface. Its `address_bits`
parameter defaults to 32; data remains 32 bits with four byte enables.
Members use the signal names below, without a bus-name prefix:
`dbus.valid`, `imem.a`, etc.

The `initiator` and `target` modports carry reads, writes, CBOs, and
posted-operation status. `read_initiator` and `read_target` expose only
`a`, `valid`, `rdata`, and `ready`. `cache_initiator` adds incoming
invalidation signals to a read bus. `memory_initiator` and `memory_target`
carry writes and memory transaction snooping, but not CBOs.
`probe_initiator` and `probe_target` carry a cache-probe `hit` response.
`monitor` provides read-only access to all signals.

Optional capabilities default to disabled. Enable a capability on the
interface instance before driving its signals:

| Parameter | Signals enabled | Disabled values |
| --- | --- | --- |
| `writeable` | `wrq`, `wdata`, `wbe` | All zero (read-only) |
| `cache_ops` | `cbo` | `CBO_NONE` |
| `posted` | `busy` | Zero |
| `snoop` | `a_in`, `inval` | Zero |
| `geographical` | `inval_geo` | Zero |
| `dma` | `cpu` | One (CPU-only memory) |
| `preparable` | `prepare` | Zero |
| `probe` | `hit` | Zero |

For example:

```systemverilog
bus_if ibus();
bus_if #(.writeable(1'b1), .cache_ops(1'b1), .posted(1'b1)) dbus();
bus_if #(.address_bits(ram_size_bits), .writeable(1'b1),
         .snoop(1'b1)) mem();
```

Disabled fields need no connection or driver in either endpoint. Optional
controls have `tri0` pull defaults (`cpu` uses `tri1`); data and snoop
addresses use `tri`. Disabled capabilities additionally have explicit
constant drivers because Quartus does not synthesize interface pull
defaults reliably. Enabled fields must have a driver for synthesis, and
disabled fields must not be driven by an endpoint. Procedural producers
use local variables and continuous assignments to drive these nets.
Geographical invalidation also uses `a_in`; enable `snoop` when supplying
geographical addresses.

The FPGA benchmark wrapper retains scalar physical pins. Its former
`mem_addr_i`, `mem_wr`, and `mem_cpu` sidebands map to `mem.a_in`,
`mem.inval`, and `mem.cpu`, respectively. A CPU-only memory controller
leaves `dma` disabled, supplies the accepted transaction address on
`a_in`, and pulses `inval` on each memory write. These sidebands remain
independent of CPU requests so other memory agents can invalidate icache
entries. D-stage cache lookup bypasses are pipeline connections, not
standard transaction buses.

Run the interface default/override regression with
`make -C test/bench check-busif`.

### DMA data-cache snooping

`WITH_DMA_SNOOP` enables the optional synchronous DMA interface on
`myriscv`; it defaults to zero. With the feature disabled, its outputs
are zero. With no data cache or no RAM, an enabled interface grants
ownership and returns a miss.

The memory controller asserts `dma_claim` and holds it until the DMA
operation is finished. With a data cache, it waits for `dma_grant`
before starting the DMA memory transaction or snoop. The cache then
blocks new cacheable CPU requests until ownership is released. Until the
grant, the controller must allow earlier CPU memory requests and posted
operations to complete.

The grant covers the data cache, not the memory arbiter: an instruction
fetch can already be in progress or arrive while DMA owns the cache. The
controller must drain any independently outstanding or posted external
memory transactions before starting DMA and must defer new CPU memory
transactions while DMA has exclusive ownership. With no data cache,
`dma_grant` simply follows `dma_claim`; it neither drains nor blocks CPU
memory requests. The controller must do that itself before DMA, even
though every snoop will miss. With no RAM, the grant likewise follows the
claim and every snoop misses.

#### Grant latency and priority

The claim is registered. A CPU lookup or replay accepted before the
registered claim takes effect must be retained, and any scheduled cache
RAM write must finish. A miss can require a dirty victim writeback
followed by a fill. If the claim is present when the writeback completes,
the cache pauses before issuing the fill; it also pauses before a clean
fill if the claim is already present. The CPU request resumes after DMA
releases ownership. A fill already issued cannot be withdrawn and must
complete before the grant. A CBO or cache-as-RAM write can also require
a writeback and its scheduled cache RAM update before the grant.

After a dirty writeback, the victim remains available to the snoop until
the postponed fill replaces it. The controller must complete each DMA
memory transaction before releasing ownership: a DMA write to the victim
is then safe to discard from the cache, and a write to the requested
fill address is observed by the subsequent fill. The grant waits for
`mem.busy` to clear, including any posted writeback.

The core's memory arbiter gives data requests priority when idle, but
cannot preempt an instruction request already in progress, and inserts
an idle cycle between transactions. Thus one pending data request can
still wait behind an earlier instruction-memory transaction.

For a continuously enabled, reset-free core with an initially unowned
cache and a continuously asserted claim, a conservative cache-side bound
from the edge sampling the claim to grant assertion is `R + B + 4`
CPU cycles, where:

- `R` bounds the remaining time to a sampled `dmem.ready` for each
  pending or newly asserted data-memory transaction. At most one such
  transaction must complete before grant. The bound must include
  arbiter latency, any earlier instruction transaction, controller
  arbitration, and memory response time.
- `B` bounds the time after that response, or after the claim
  if none is needed, until `mem.busy` becomes and remains low through
  the grant. It includes all relevant posted work.

The four-cycle allowance covers claim/lookup registration, completion
and cache RAM write, and grant registration. This is a conservative
controller-dependent bound, not an end-to-end pin-to-pin guarantee.
Deasserted `clken`, unbounded memory or posted work, or starvation of a
CPU transaction makes the wall-clock grant delay unbounded. The bound
also excludes independently outstanding instruction transactions that
the controller must drain after grant.

A high-priority DMA claimant must not prevent a CPU request needed to
reach the grant from completing: doing so can deadlock. This includes an
already issued fill or a dirty writeback, as well as an earlier
instruction transaction blocking that data request. The controller need
not service the subsequent fill before granting DMA. The current design
does not guarantee a high-priority DMA deadline independent of CPU
memory progress. In particular, a DMA operation waiting for grant must
not keep `mem.busy` asserted unless it can complete independently of that
grant.

While `dma_grant` is asserted, the controller may perform the memory
transaction and the cache snoop in parallel. It holds `dma_claim` until
the snoop is complete and the memory transaction is globally observable,
then releases it. This prevents a CPU cache access, fill, or writeback
from racing the DMA transaction. `dma_valid`, `dma_a`, `dma_wrq`,
`dma_wdata`, and `dma_wbe` are the request; `dma_ready`, `dma_hit`, and
`dma_rdata` are the response. Their valid/ready behavior follows the
standard bus protocol. The controller must not release ownership with a
snoop request still in flight, and must finish each DMA memory transaction
before initiating the next one.

The snoop is word-addressed using the low `ram_size_bits` address bits.
It reports a hit only for a valid matching line, whether clean or dirty.
For reads, a hit returns the cache data and a miss leaves `dma_rdata`
undefined. The controller selects that data over its memory read on a
hit. Writes update enabled bytes of a matching cache line without
allocating on a miss. The controller must also perform the DMA write to
memory. A clean line remains clean; a dirty line retains its per-byte
dirty mask, including bytes updated by DMA that were already dirty. A
snoop never initiates a memory transaction.

CPU stores mark their enabled bytes dirty. Eviction, `CBO_CLEAN`, and
`CBO_FLUSH` write back only those bytes using `dmem.wbe`; the memory
controller must honor the byte enables. This prevents a writeback from
overwriting independently modified clean bytes. It does not by itself
order CPU and DMA writes to the same byte or make early speculative DMA
transactions safe.

Once ownership is granted, a request presented to an idle snoop port
receives a response within three enabled clock cycles after its sampling
edge, independent of external-memory latency. Consecutive requests may
wait an additional cycle for the previous response to retire. Clock
cycles with `clken` low do not count. The interface does not invalidate
LR/SC reservations; DMA and LR/SC are not coherent.

For end-to-end timing, add claim synchronization and pin/register
overheads, the grant delay, and any remaining controller drain to the
longer of the post-grant snoop and DMA memory response, plus response
selection and output staging. The parallel maximum applies only where the
controller actually overlaps the memory transaction and snoop. A memory
latency bound for a highest-priority DMA request is not automatically a
bound for the CPU transactions needed before grant.

Starting the SDRAM transaction *before* grant requires additional
controller mechanisms not provided by this interface. For example, an
early read can become stale if a dirty line is written back and evicted
before the snoop reports a miss; an early write can be overwritten by a
later CPU writeback. Such speculation needs appropriate conflict
detection, validation/retry, or equivalent ordering; a speculative
write must not become globally visible prematurely.

Ownership prevents cache/memory incoherence during the DMA transaction;
it does not eliminate application-level RAW, WAR, or WAW races between
CPU and DMA accesses. CPU transactions remain ordered with respect to
CPU transactions, and DMA transactions with respect to DMA transactions.
Software must use the appropriate synchronization, including `FENCE`
where required; LR/SC coherence with DMA is not provided.

DMA memory writes must still generate the external `mem.inval` snoop for
instruction-cache invalidation. The directed data-cache regression runs
with `make -C test/bench check-dcache-dma`; the full-core ownership
regression runs with `make -C test run-dma-ownership`.

## Bus specification

At the current time, there is no support for bus clocks ≠ core clocks,
burst transactions, or asynchronous transactions. Those might become
future extensions. All transactions are currently 32 bits wide.

Bit- and byte-ordering are both littleendian.

### Standard bus behavior

#### Signal descriptions

- **Signals from the initiator:**

  - `prepare`: an advisory indication that a potentially latency-critical
    request may follow. It is not a request, does not make the other
    signals valid, and may be asserted or withdrawn independently of
    `valid`. A target may ignore it. Only the DMA cache probe currently
    acts on this signal.

  - `valid`: indicates that the defined output signals are valid and
    stable and constitute a transaction request. When `valid` = `0`,
    the other request fields are *undefined* and *must* be ignored by
    the target, except `prepare`. Once `valid` has been asserted, all
    defined transaction fields (including `valid` itself) *must* be held
    stable until the target
    indicates that the transaction is complete (`ready` = `1`).
	- After a clock edge with `ready` = `1`, the transaction is
	  complete, and if `valid` is still asserted at the next clock edge
      it starts a new transaction. The initiator is *not* required to
	  pulse `valid` to `0` to initiate a new transaction.
	- Thus, if the initiator does not wish to initiate a new
      transaction, it *must* combinatorially deassert `valid`.

  - `a`: the requested transaction address. The target *may* ignore
    bits `[1:0]`; they are provided solely for the benefit of I/O
    devices that wants to control read side effects on a sub-word
    granularity. The `ibus` and thus the `imem` bus never set those bits
    and they are retained simply a convenience for simulation
    debugging.

  - `wrq`: write request. `1` for write requests, `0` for read requests.

  - `wdata`: write data. *Undefined* if `wrq` = `0`.

  - `wbe`: write byte enables. *Undefined* if `wrq` = `0`.

- **Signals from the target:**

  - `ready`: the requested transaction in complete and the output
    signals are valid and stable. When `ready` = `0` all other signals are
    *undefined* and *must* be ignored by the initiator. A clock edge with
    `ready` = `1` terminates a transaction, and the initiator is
    allowed to begin another request in the very next cycle by keeping
    `valid` asserted, otherwise it *must* combinatorially deassert
    `valid`.
	- There is no requirement to pulse `ready` to `0` if the target
	  can fulfill the new request immediately, and a target that can
	  always fulfill a request in a single cycle is
      allowed to tie `ready` to `1`.

  - `rdata`: the data read. *Undefined* if `ready` = `0` or if the
    transaction being terminated is not a read request (a write or CBO
    request.)

  - `busy`: asserted if an operation has been posted but is not yet
    globally observable (by icache, dcache, DMA, and I/O devices.)
    - Buses that only support read transactions (`ibus`, `imem`)
      inherently do not support posted transactions (since the
      acknowledgement carries the read data return) and thus have no
      `busy` signal (equivalent to `busy` being hard-wired to `0`.)
	- The target *must* assert `busy` no later than the same cycle in
      which it asserts `ready` upon accepting the posted transaction,
      and keep it asserted until *all* transactions have completed
      downstream.
	- The initiator *must not* expect that the number of assertions or
      deassertions of `busy` is related to the number of transactions
      submitted.
    - A target *may* assert `ready` to acknowledge a store or CBO request
      while keeping `busy` asserted until all its pending operations are
      all globally observable.
    - The initiator *may* request new transactions by asserting
      `valid`, and the target *may* accept any number of transactions
	  before deasserting `busy`.
	- The target *may* assert `busy` spontaneously at any time, even
      when not in response to an initiator-requested transaction.
	- If `valid` = `busy` = `0`, the bus, including all its downstream
      transactors, is considered quiescent.
	- A `fence` operation holds the pipeline until all buses are
      quiescent.
	- A `fence.i` operation will additionally restart the
	  pipeline from the fetch stage after completion.

#### Alignment

- The core transparently handles misaligned instruction fetches,
  loads, or stores, breaking them into multiple transactions if
  necessary. Other initiators may behave differently.

#### Narrow devices

(At least) the `dbus` and `io` buses support I/O devices narrower than
32 bits:

- The `a[1:0]` bits are defined from the core to be the full base
  address of the transation down to the byte level, and the core will
  replicate `wdata` across all appropriate byte lanes even if the
  corresponding `wbe` bits are not set.
  - For byte operations: all `wdata` bytes carry the same data.
  - For halfword operations to even addresses: `wdata[15:0]` and
    `wdata[31:16]` and carry the same data.
  - For halfword operations to odd addresses: `wdata[23:8]` and
  `{ wdata[7:0], wdata[31:24] }` carry the same data.
  - Split transactions due to misaligned word or halfword operations do
    *not* necessarily produce the same `wdata` output as a pair of aligned
    halfword or byte operations.
    - In the current implementation, the `wdata` bus contains the
      rotated equivalent of the aligned data of the full operation.

- Narrow devices should similarly duplicate their output across the
  `rdata` signal bus.

- There is no support for subdividing operations, thus software is
  responsible for using the proper size operations for the target
  device, or a bus adapter is necessary.

### Special cases

The following special cases apply to specific buses.

#### `ibus` special cases

- The `ibus` uniquely allows the initiator to "change its mind" and
  either deassert `valid` or change the request address before a
  transaction is complete. The target *must not* assert
  `ready` until the transaction reflecting the *current* value of `a`
  is complete.

  - This is transparently handled by the icache and TCM and does *not*
    apply to the `imem` bus.

#### `dbus` special cases

- **Write combining:** the initiator may combine the pending upper
  fragment of a misaligned store with the lower fragment of the
  immediately following store when they target the same 32-bit word.
  This is permitted only for addresses below `uc_base`; the resulting
  transaction has the union of both stores' byte enables, and later
  store data takes precedence for overlapping byte lanes. Targets must
  accept any byte-enable combination and must not require misaligned
  stores to appear as separate transactions.

- **Additional signals from initiator**

  - `cbo`: cache block operation. If nonzero (not `CBO_NONE`), the
    transaction is a cache block operation (`CBO_INVAL`, `CBO_CLEAN`,
    `CBO_FLUSH`). No data is returned from a cache block operation
    (`rdata` is *undefined*) and they are allowed to be posted like
    write transactions.

- **Additional signals from target**

#### `imem` special cases

- **Additional signals from target:**

  - `a_in`: the currently accessed memory address. Used
    to invalidate icache entries as a result of data writes or
    DMA. Must equal `a` while `ready` is asserted (this requirement
    might be relaxed in the future.)

  - `inval`: asserted when the icache should invalidate the line
    containing the memory address given by `a_in`.

  - `inval_geo`: asserted when the icache should invalidate the line
    geographically specified by `a_in`. Support for geographical
    icache invalidation is *optional* if the icache is guaranteed to
    start out invalidated on power on or after reset.
