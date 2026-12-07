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

### Timing diagram conventions

The diagrams are examples, not required waveforms. Rising clock edges are
the sampling points; signal transitions offset from an edge represent
propagation, not a specified delay. Hatched buses are undefined. Curved
arrows show combinatorial dependencies; blue double arrows mark
worst-case distances in enabled clock cycles.

When multiple worst-case arrows terminate at the same event, use the
**later** of their deadlines. For example, arrows of 6 clocks from A and
4 clocks from B to C mean that C occurs no later than
`max(A + 6, B + 4)`; they do not assert that both individual deadlines
must be met. A response shown just after a clock edge is asserted as a
consequence of that edge, but is sampled at a subsequent enabled edge.

### DMA data-cache snooping

`WITH_DMA_SNOOP` enables the optional synchronous DMA interface on
`myriscv`; it defaults to zero. The `dma` port is a `bus_if.probe_target`;
instantiate it with `address_bits=ram_size_bits`, `writeable=1`,
`preparable=1`, and `probe=1`. With snooping disabled, its outputs are
zero and no requests are accepted. With no data cache or no RAM, an
enabled port returns a registered miss.

The initiator may assert `dma.prepare` before it has an address or a
transaction to submit. **It may withdraw `prepare` without ever asserting
`valid`**; no transaction or cache update results. `prepare` may also
change while `valid` is asserted. The cache can pause new cacheable CPU
requests while `prepare` is high, so an indefinitely asserted hint can
starve those requests. Releasing it allows CPU progress when no snoop is
pending.

`dma.valid` is itself the request; no prior `prepare` or grant is
required. The initiator holds the address, write controls, and `valid`
stable until `dma.ready`, as on the standard bus. Once asserted, `valid`
cannot be withdrawn or changed before completion: a write snoop may have
already changed the cache. The controller must not issue a speculative
`valid` that it may later cancel. An arbiter can withdraw `prepare` and
select another request before asserting `valid` for the final request.
`dma.hit` is meaningful when `ready` is asserted.

The snoop is word-addressed using the low `ram_size_bits` address bits.
It reports a hit only for a valid matching line, whether clean or dirty.
For reads, a hit returns the cache data and a miss leaves `dma.rdata`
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
order CPU and DMA writes to the same byte or make speculative DMA
transactions safe.

#### Response latency and priority

The cache stops admitting new cacheable CPU requests while `prepare`,
`valid`, or an in-flight snoop is present. A CPU replay already accepted
must finish, as must any scheduled cache RAM write. An issued fill or
writeback cannot be withdrawn. A miss may need a dirty writeback followed
by a fill; the cache pauses before that fill if `prepare` or `valid` is
present at the writeback response. A clean miss likewise pauses before
its fill. The victim remains available to the snoop while the fill is
paused. CBOs and cache-as-RAM writes can require a writeback and RAM
update before the snoop can start.

When the snoop port and cache are idle, with no pending RAM write or CPU
replay, a request sampled at an enabled edge produces `ready` within two
cycles for a read or miss, or three cycles for a write hit. A consecutive
request can require one additional cycle as the preceding response
retires. These bounds do not require `prepare`. The initiator and cache
must treat transactions as sampled only on edges with `clken` asserted.

![A withdrawn prepare hint followed by an unprepared DMA read](timing/dma-read-prepare.svg)

![An idle-cache DMA write hit](timing/dma-write-hit.svg)

For a continuously enabled, reset-free core and no earlier DMA snoop, a
conservative bound from the first edge sampling `valid` to `ready` is
`R + 7` CPU cycles. `R` bounds the time to the sampled `dmem.ready` of
the one pending or newly issued data-memory transaction that must finish
before the snoop; use zero if none is needed. It includes the core
arbiter, any earlier instruction transaction, external arbitration and
memory response. The remaining allowance covers a prior replay, RAM
update, and the snoop itself. The snoop does not wait for `mem.busy`:
that signal may include the DMA memory transaction being performed in
parallel. Clock cycles with `clken` low, unbounded memory latency, or
starvation of the preceding CPU transaction make wall-clock latency
unbounded.

For the illustrated dirty miss, if `valid` is already asserted when the
writeback response is sampled at B and no earlier DMA snoop is pending,
`ready` is asserted within four enabled clocks of B, including for a
write hit. The `R + 7` bound also applies from A. The paired markers use
the later-deadline convention above.

![A DMA probe between a dirty writeback and a paused fill](timing/dma-writeback-fill.svg)

The core arbiter gives data requests priority when idle, but cannot
preempt an instruction request already in progress and inserts an idle
cycle between transactions. A higher-priority DMA operation must allow
an issued CPU fill or writeback, and any earlier instruction transaction
blocking it, to complete. Otherwise a snoop waiting for that CPU
transaction can deadlock. It need not wait for a subsequent paused fill.
The bound does not establish an end-to-end pin-to-pin deadline.

#### Memory ordering

The snoop and the corresponding DMA memory transaction may run in
parallel, but `ready` ends only the **cache probe**, not the memory
transaction. The cache can resume CPU work immediately after `ready`
when `prepare` is low. Neither `prepare` nor `valid` reserves the external
memory bus or guarantees that a DMA transaction has committed.

The external controller must serialize DMA memory operations with CPU
memory operations and posted writes so that they agree with the cache
probe. In particular, an earlier CPU writeback must not overwrite a later
DMA write, and a resumed CPU fill or writeback must not overtake the DMA
transaction. A single-transaction SDRAM controller provides serialization
only for operations actually accepted in the appropriate order; the
arbiter must also account for an earlier CPU request still waiting behind
another transaction or generated by an already accepted CPU replay.
If speculative DMA memory access can violate that ordering, the
controller needs conflict detection and retry, deferred commitment, or
equivalent serialization. A read that misses after a dirty line has been
evicted must not use a stale speculative memory result.

The controller must also preserve DMA-to-DMA ordering and must not expose
a DMA read result until both memory and the probe have completed. Account
for synchronization, the longer of the overlapping probe and memory
latencies, response selection, and output staging in any end-to-end bound.
Software remains responsible for application-level CPU/DMA RAW, WAR, and
WAW races and appropriate synchronization, including `FENCE` where
required. The interface does not make LR/SC coherent with DMA.

DMA memory writes must still generate the external `mem.inval` snoop for
instruction-cache invalidation. The directed data-cache regression runs
with `make -C test/bench check-dcache-dma`; the full-core regressions run
with `make -C test run-dma-ownership run-dma-no-ram`.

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

The standard example holds `valid` through each completion edge; the
separate I/O example below shows the core's combinatorial withdrawal.

![A stalled transfer followed by a back-to-back transfer](timing/valid-ready.svg)

![Posted writes and bus quiescence](timing/posted-busy.svg)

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

![An instruction request redirected before completion](timing/ibus-redirect.svg)

#### `io` special case

The core drives `io.valid` as `io_pending & ~io.ready`. Consequently,
`valid` falls combinatorially when `ready` rises, before the edge at which
the core samples the response. The I/O target must capture the request
while `valid` is high and retain its response until that sampling edge;
it must not require `valid` still to be high at that edge. Avoid a
combinatorial `valid`-to-`ready` loop. The diagram shows a registered
target response; `io_pending` is internal to the core.

![The I/O initiator drops valid combinatorially on ready](timing/io-ready-valid.svg)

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
