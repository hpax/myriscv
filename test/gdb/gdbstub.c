/* Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com> */
#include "gdbstub.h"
#include "gdbstub_arch.h"

#if GDBSTUB_CONTEXTS < 2 || GDBSTUB_CONTEXTS > 32
#error GDBSTUB_CONTEXTS must be between 2 and 32
#endif

#define CSR_DCSR 0x7b0
#define CSR_DPC  0x7b1
#define DCSR_STEP 4u

enum {
    csr_count = 0
#define CSR(name, number, writable) + 1
#include "csrs.inc"
#undef CSR
};

struct csr_desc {
    const char *name;
    unsigned int number;
    unsigned int writable;
};

static const struct csr_desc csrs[] = {
#define CSR(name, number, writable) { #name, number, writable },
#include "csrs.inc"
#undef CSR
};

enum {
    context_base = 33,
    csr_base = context_base + 32 * (GDBSTUB_CONTEXTS - 1),
    reg_count = csr_base + csr_count,
    packet_size = reg_count * 8 + 256,
    max_breakpoints = 16
};

struct breakpoint {
    uint32_t address;
    uint8_t bytes[4];
    uint8_t size;
};

static uint32_t regs[GDBSTUB_CONTEXTS - 1][32];
static uint32_t dirty;
static struct breakpoint breakpoints[max_breakpoints];
static char input[packet_size + 1], output[packet_size + 1];
static int no_ack, awaiting_stop;
static const char hex[] = "0123456789abcdef";

static int digit(char c)
{
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static int read_byte(unsigned char *c)
{
    return gdbstub_read(c, 1) == 1 ? 0 : -1;
}

static int write_all(const void *data, size_t size)
{
    const unsigned char *p = data;
    while (size) {
	int n = gdbstub_write(p, size);
	if (n <= 0 || (size_t)n > size) return -1;
	p += n;
	size -= n;
    }
    return 0;
}

static int send_packet(const char *data, size_t length)
{
    unsigned char c, sum;
    do {
	sum = 0;
	if (write_all("$", 1)) return -1;
	for (size_t i = 0; i < length; i++) {
	    c = (unsigned char)data[i];
	    if (c == '$' || c == '#' || c == '}' || c == '*') {
		unsigned char escaped[2] = { '}', (unsigned char)(c ^ 0x20) };
		sum += escaped[0] + escaped[1];
		if (write_all(escaped, 2)) return -1;
	    } else {
		sum += c;
		if (write_all(&c, 1)) return -1;
	    }
	}
	char end[3] = { '#', hex[sum >> 4], hex[sum & 15] };
	if (write_all(end, sizeof(end))) return -1;
	if (no_ack) return 0;
	if (read_byte(&c)) return -1;
    } while (c == '-');
    return c == '+' ? 0 : -1;
}

static int receive_packet(void)
{
    unsigned char c, sum, a, b;
    size_t n;
    for (;;) {
	do {
	    if (read_byte(&c)) return -1;
	} while (c != '$');
	sum = 0;
	n = 0;
	int escaped = 0, overflow = 0;
	for (;;) {
	    if (read_byte(&c)) return -1;
	    if (c == '#' && !escaped) break;
	    sum += c;
	    if (!escaped && c == '}') {
		escaped = 1;
		continue;
	    }
	    if (escaped) {
		c ^= 0x20;
		escaped = 0;
	    }
	    if (n < packet_size) input[n++] = (char)c;
	    else overflow = 1;
	}
	if (read_byte(&a) || read_byte(&b)) return -1;
	int hi = digit((char)a), lo = digit((char)b);
	int valid = hi >= 0 && lo >= 0 && sum == (unsigned)(hi * 16 + lo) &&
		    !overflow && !escaped;
	if (!no_ack && write_all(valid ? "+" : "-", 1)) return -1;
	if (valid) {
	    input[n] = 0;
	    return (int)n;
	}
    }
}

static int equal(const char *a, const char *b)
{
    while (*a && *a == *b) a++, b++;
    return *a == *b;
}

static int prefix(const char *s, const char *p)
{
    while (*p && *s == *p) s++, p++;
    return !*p;
}

static size_t length(const char *s)
{
    size_t n = 0;
    while (s[n]) n++;
    return n;
}

static int parse_hex(const char **s, uint32_t *value)
{
    uint32_t v = 0;
    unsigned int n = 0;
    int d;
    while ((d = digit(**s)) >= 0) {
	if (++n > 8) return -1;
	v = (v << 4) | (unsigned)d;
	(*s)++;
    }
    if (!n) return -1;
    *value = v;
    return 0;
}

static int parse_word(const char *s, uint32_t *v)
{
    uint32_t value = 0;
    for (unsigned int i = 0; i < 4; i++) {
	int a = digit(s[2*i]), b = digit(s[2*i+1]);
	if (a < 0 || b < 0) return -1;
	value |= (uint32_t)(a * 16 + b) << (8*i);
    }
    *v = value;
    return 0;
}

static void put_word(char *s, uint32_t value)
{
    for (unsigned int i = 0; i < 4; i++) {
	unsigned int b = (value >> (8*i)) & 255;
	s[2*i] = hex[b >> 4];
	s[2*i+1] = hex[b & 15];
    }
}

struct writer {
    size_t pos, start, used, limit;
    char *buf;
};

static void emit(struct writer *w, const char *s)
{
    while (*s) {
	if (w->pos >= w->start && w->used < w->limit)
	    w->buf[w->used++] = *s;
	w->pos++;
	s++;
    }
}

static void number(struct writer *w, uint32_t value, unsigned int base)
{
    char tmp[11];
    unsigned int n = 0;
    do {
	tmp[n++] = hex[value % base];
	value /= base;
    } while (value);
    while (n) {
	char s[2] = { tmp[--n], 0 };
	emit(w, s);
    }
}

static void reg_name(struct writer *w, unsigned int reg)
{
    if (reg < 32) {
	emit(w, "x");
	number(w, reg, 10);
    } else if (reg == 32) {
	emit(w, "pc");
    } else if (reg < csr_base) {
	reg -= context_base;
	emit(w, "ctx");
	number(w, reg / 32 + (reg / 32 >= GDBSTUB_DEBUG_CONTEXT), 10);
	emit(w, "_x");
	number(w, reg % 32, 10);
    } else {
	emit(w, csrs[reg - csr_base].name);
    }
}

static size_t target_xml(size_t offset, size_t max)
{
    struct writer w = { 0, offset, 0, max, output + 1 };
    emit(&w, "<?xml version=\"1.0\"?><!DOCTYPE target SYSTEM \"gdb-target.dtd\">"
	 "<target><architecture>riscv:rv32</architecture>"
	 "<feature name=\"org.gnu.gdb.riscv.cpu\">");
    for (unsigned int i = 0; i < reg_count; i++) {
	if (i == context_base)
	    emit(&w, "</feature><feature name=\"org.myriscv.contexts\">");
	if (i == csr_base)
	    emit(&w, "</feature><feature name=\"org.myriscv.csrs\">");
	emit(&w, "<reg name=\"");
	reg_name(&w, i);
	emit(&w, "\" bitsize=\"32\" regnum=\"");
	number(&w, i, 10);
	emit(&w, "\"");
	if (i == 32) emit(&w, " type=\"code_ptr\"");
	emit(&w, "/>");
    }
    emit(&w, "</feature></target>");
    output[0] = offset < w.pos && w.used < w.pos - offset ? 'm' : 'l';
    return w.used + 1;
}

static size_t register_info(unsigned int reg)
{
    static const char *const abi_names[32] = {
	"zero", "ra", "sp", "gp", "tp", "t0", "t1", "t2",
	"s0", "s1", "a0", "a1", "a2", "a3", "a4", "a5",
	"a6", "a7", "s2", "s3", "s4", "s5", "s6", "s7",
	"s8", "s9", "s10", "s11", "t3", "t4", "t5", "t6"
    };
    struct writer w = { 0, 0, 0, packet_size, output };
    emit(&w, "name:");
    if (reg < 32) {
	emit(&w, abi_names[reg]);
	emit(&w, ";alt-name:");
	reg_name(&w, reg);
    } else {
	reg_name(&w, reg);
    }
    emit(&w, ";bitsize:32;offset:");
    number(&w, reg * 4, 10);
    emit(&w, ";encoding:uint;format:hex;set:");
    emit(&w, reg < context_base ? "General Purpose Registers" :
	     reg < csr_base ? "Contexts" : "Control and Status Registers");
    if (reg == 32) emit(&w, ";generic:pc");
    if (reg == 1) emit(&w, ";generic:ra");
    if (reg == 2) emit(&w, ";generic:sp");
    if (reg == 8) emit(&w, ";generic:fp");
    if (reg >= 10 && reg <= 17) {
	emit(&w, ";generic:arg");
	number(&w, reg - 9, 10);
    }
    emit(&w, ";");
    return w.used;
}

static unsigned int active_context(void)
{
    return (gdbstub_read_csr(CSR_DCSR) >> 21) & 31;
}

static uint32_t get_register(unsigned int reg)
{
    if (reg < 32) {
	unsigned int ctx = active_context();
	if (!reg || ctx >= GDBSTUB_CONTEXTS ||
	    ctx == GDBSTUB_DEBUG_CONTEXT) return 0;
	return regs[ctx - (ctx > GDBSTUB_DEBUG_CONTEXT)][reg];
    }
    if (reg == 32) return gdbstub_read_csr(CSR_DPC) & ~1u;
    if (reg < csr_base) {
	reg -= context_base;
	return reg % 32 ? regs[reg / 32][reg % 32] : 0;
    }
    return gdbstub_read_csr(csrs[reg - csr_base].number);
}

static int set_register(unsigned int reg, uint32_t value)
{
    if (reg < 32) {
	unsigned int ctx = active_context();
	if (ctx >= GDBSTUB_CONTEXTS || ctx == GDBSTUB_DEBUG_CONTEXT) return -1;
	if (reg) {
	    regs[ctx - (ctx > GDBSTUB_DEBUG_CONTEXT)][reg] = value;
	    dirty |= 1u << ctx;
	}
    } else if (reg == 32) {
	gdbstub_write_csr(CSR_DPC, value & ~1u);
    } else if (reg < csr_base) {
	reg -= context_base;
	if (reg % 32) {
	    regs[reg / 32][reg % 32] = value;
	    unsigned int ctx = reg / 32 + (reg / 32 >= GDBSTUB_DEBUG_CONTEXT);
	    dirty |= 1u << ctx;
	}
    } else {
	const struct csr_desc *csr = &csrs[reg - csr_base];
	if (!csr->writable) return -1;
	if (csr->number == CSR_DCSR) {
	    unsigned int ctx = (value >> 21) & 31;
	    if (ctx >= GDBSTUB_CONTEXTS || ctx == GDBSTUB_DEBUG_CONTEXT)
		return -1;
	}
	gdbstub_write_csr(csr->number, value);
    }
    return 0;
}

static int set_all_registers(const char *p)
{
    uint32_t value, core[33], old_core[33];
    unsigned int ctx = active_context();
    if (ctx >= GDBSTUB_CONTEXTS || ctx == GDBSTUB_DEBUG_CONTEXT ||
	length(p) != reg_count * 8u) return -1;
    for (unsigned int i = 0; i < reg_count; i++) {
	if (parse_word(p + 8*i, &value)) return -1;
	if (i < 33) {
	    core[i] = value;
	    old_core[i] = get_register(i);
	} else if (i >= csr_base &&
		   csrs[i - csr_base].number == CSR_DCSR &&
		   (((value >> 21) & 31) >= GDBSTUB_CONTEXTS ||
		    ((value >> 21) & 31) == GDBSTUB_DEBUG_CONTEXT)) {
	    return -1;
	}
    }
    for (unsigned int i = context_base; i < csr_base; i++) {
	parse_word(p + 8*i, &value);
	if (value != get_register(i)) set_register(i, value);
    }
    for (unsigned int i = 1; i < 33; i++) {
	if (core[i] != old_core[i]) set_register(i, core[i]);
    }
    for (unsigned int i = csr_base; i < reg_count; i++) {
	const struct csr_desc *csr = &csrs[i - csr_base];
	parse_word(p + 8*i, &value);
	/* PC and DPC alias; a changed PC takes precedence. */
	if (csr->writable && !(csr->number == CSR_DPC &&
			       core[32] != old_core[32]) &&
	    value != get_register(i))
	    set_register(i, value);
    }
    return 0;
}

static int memory_range(uint32_t address, uint32_t size)
{
    return !size || address <= UINT32_MAX - (size - 1);
}

static int overlaps_breakpoint(uint32_t address, uint32_t size)
{
    if (!size) return 0;
    for (unsigned int i = 0; i < max_breakpoints; i++)
	if (breakpoints[i].size &&
	    address <= breakpoints[i].address + breakpoints[i].size - 1 &&
	    breakpoints[i].address <= address + size - 1)
	    return 1;
    return 0;
}

static int breakpoint_command(uint32_t address, uint32_t size, int insert)
{
    unsigned int i, free_slot = max_breakpoints;
    if ((size != 2 && size != 4) || (address & 1) ||
	!memory_range(address, size)) return -1;
    for (i = 0; i < max_breakpoints; i++) {
	if (!breakpoints[i].size) free_slot = i;
	else if (breakpoints[i].address == address) break;
	else if (address <= breakpoints[i].address + breakpoints[i].size - 1 &&
		 breakpoints[i].address <= address + size - 1) return -1;
    }
    if (insert) {
	static const uint8_t trap2[] = { 0x02, 0x90 };
	static const uint8_t trap4[] = { 0x73, 0x00, 0x10, 0x00 };
	if (i != max_breakpoints) return breakpoints[i].size == size ? 0 : -1;
	if (free_slot == max_breakpoints) return -1;
	struct breakpoint *bp = &breakpoints[free_slot];
	if (gdbstub_read_memory(address, bp->bytes, size) ||
	    gdbstub_write_memory(address, size == 2 ? trap2 : trap4, size))
	    return -1;
	bp->address = address;
	bp->size = (uint8_t)size;
    } else {
	if (i == max_breakpoints || breakpoints[i].size != size) return -1;
	if (gdbstub_write_memory(address, breakpoints[i].bytes, size)) return -1;
	breakpoints[i].size = 0;
    }
    gdbstub_sync_memory(address, size);
    return 0;
}

static int remove_breakpoints(void)
{
    for (unsigned int i = 0; i < max_breakpoints; i++) {
	if (breakpoints[i].size &&
	    breakpoint_command(breakpoints[i].address, breakpoints[i].size, 0))
	    return -1;
    }
    return 0;
}

static const char *stop_reply(void)
{
    unsigned int cause = (gdbstub_read_csr(CSR_DCSR) >> 6) & 63;
    if (cause == 2) return "S04";
    if (cause == 0 || cause == 1 || cause == 5 || cause == 7) return "S0b";
    return "S05";
}

static int resume(int step, const char *address)
{
    uint32_t pc;
    if (*address) {
	if (parse_hex(&address, &pc) || *address || (pc & 1)) return -1;
	gdbstub_write_csr(CSR_DPC, pc);
    }
    uint32_t dcsr = gdbstub_read_csr(CSR_DCSR);
    gdbstub_write_csr(CSR_DCSR, (dcsr & ~DCSR_STEP) | (step ? DCSR_STEP : 0));
    return 0;
}

int gdbstub_run(void)
{
    int result = -1;
    gdbstub_on_entry();
    dirty = 0;
    if (active_context() >= GDBSTUB_CONTEXTS ||
	active_context() == GDBSTUB_DEBUG_CONTEXT) goto out;
    for (unsigned int i = 0; i < GDBSTUB_CONTEXTS; i++) {
	if (i == GDBSTUB_DEBUG_CONTEXT) continue;
	unsigned int slot = i - (i > GDBSTUB_DEBUG_CONTEXT);
	debug_rdregs(regs[slot], i);
	regs[slot][0] = 0;
    }
    if (awaiting_stop) {
	const char *stop = stop_reply();
	if (send_packet(stop, length(stop))) goto out;
	awaiting_stop = 0;
    }
    for (;;) {
	int n = receive_packet();
	if (n < 0) goto out;
	const char *p = input + 1;
	const char *reply = "";
	size_t reply_size = 0;
	uint32_t a, b;
	int action = 0, switch_no_ack = 0;

	switch (input[0]) {
	case '?': reply = stop_reply(); break;
	case 'g':
	    for (unsigned int i = 0; i < reg_count; i++)
		put_word(output + 8*i, get_register(i));
	    reply = output; reply_size = reg_count * 8u; break;
	case 'G':
	    reply = set_all_registers(p) ? "E01" : "OK"; break;
	case 'p':
	    if (parse_hex(&p, &a) || *p || a >= reg_count) reply = "E01";
	    else { put_word(output, get_register(a)); reply = output; reply_size = 8; }
	    break;
	case 'P':
	    if (parse_hex(&p, &a) || *p++ != '=' || a >= reg_count ||
		length(p) != 8 || parse_word(p, &b) || set_register(a, b))
		reply = "E01";
	    else reply = "OK";
	    break;
	case 'm':
	    if (parse_hex(&p, &a) || *p++ != ',' || parse_hex(&p, &b) ||
		*p || b > packet_size / 2 || !memory_range(a, b))
		reply = "E01";
	    else {
		uint8_t bytes[64];
		uint32_t done = 0;
		reply = output;
		while (done < b) {
		    size_t count = b - done > sizeof(bytes) ? sizeof(bytes) : b - done;
		    if (gdbstub_read_memory(a + done, bytes, count)) {
			reply = "E02"; break;
		    }
		    for (size_t j = 0; j < count; j++) {
			output[2*(done+j)] = hex[bytes[j] >> 4];
			output[2*(done+j)+1] = hex[bytes[j] & 15];
		    }
		    done += count;
		}
		if (reply == output) reply_size = b * 2u;
	    }
	    break;
	case 'M':
	    if (parse_hex(&p, &a) || *p++ != ',' || parse_hex(&p, &b) ||
		*p++ != ':' || b > packet_size / 2 ||
		!memory_range(a, b) || length(p) != b * 2u) reply = "E01";
	    else if (overlaps_breakpoint(a, b)) reply = "E02";
	    else {
		uint8_t bytes[64];
		uint32_t done = 0;
		reply = "OK";
		for (uint32_t i = 0; i < b * 2u; i++)
		    if (digit(p[i]) < 0) { reply = "E01"; break; }
		while (reply[0] == 'O' && done < b) {
		    size_t count = b - done > sizeof(bytes) ? sizeof(bytes) : b - done;
		    for (size_t j = 0; j < count; j++)
			bytes[j] = (uint8_t)(digit(p[2*(done+j)]) * 16 +
					     digit(p[2*(done+j)+1]));
		    if (gdbstub_write_memory(a + done, bytes, count)) {
			reply = "E02"; break;
		    }
		    done += count;
		}
		if (done) gdbstub_sync_memory(a, done);
	    }
	    break;
	case 'Z': case 'z':
	    if (*p++ != '0' || *p++ != ',' || parse_hex(&p, &a) ||
		*p++ != ',' || parse_hex(&p, &b) || *p)
		reply = "E01";
	    else reply = breakpoint_command(a, b, input[0] == 'Z') ? "E02" : "OK";
	    break;
	case 'c': case 's':
	    if (resume(input[0] == 's', p)) reply = "E01";
	    else { action = 1; awaiting_stop = 1; }
	    break;
	case 'D':
	    if (remove_breakpoints() || resume(0, "")) reply = "E02";
	    else { reply = "OK"; action = 2; }
	    break;
	case 'H':
	    reply = (equal(p, "c-1") || equal(p, "c0") || equal(p, "c1") ||
		     equal(p, "g0") || equal(p, "g1")) ? "OK" : "E01"; break;
	case 'T': reply = equal(p, "1") ? "OK" : "E01"; break;
	case 'q':
	    if (prefix(p, "Supported")) {
		struct writer w = { 0, 0, 0, packet_size, output };
		emit(&w, "PacketSize="); number(&w, packet_size, 16);
		emit(&w, ";qXfer:features:read+;QStartNoAckMode+;swbreak+");
		reply = output; reply_size = w.used;
	    } else if (prefix(p, "Xfer:features:read:target.xml:")) {
		p += length("Xfer:features:read:target.xml:");
		if (parse_hex(&p, &a) || *p++ != ',' || parse_hex(&p, &b) || *p)
		    reply = "E01";
		else { reply = output; reply_size = target_xml(a, b < packet_size-1 ? b : packet_size-1); }
	    } else if (prefix(p, "RegisterInfo")) {
		p += length("RegisterInfo");
		if (parse_hex(&p, &a) || *p || a >= reg_count) reply = "E45";
		else { reply = output; reply_size = register_info(a); }
	    } else if (equal(p, "C")) reply = "QC1";
	    else if (equal(p, "fThreadInfo")) reply = "m1";
	    else if (equal(p, "sThreadInfo")) reply = "l";
	    else if (equal(p, "Attached")) reply = "1";
	    else if (equal(p, "Offsets")) reply = "Text=0;Data=0;Bss=0";
	    else if (equal(p, "Symbol::")) reply = "OK";
	    else if (equal(p, "HostInfo") || equal(p, "ProcessInfo"))
		reply = "triple:726973637633322d756e6b6e6f776e2d6e6f6e652d656c66;endian:little;ptrsize:4;";
	    else if (prefix(p, "ThreadStopInfo")) reply = stop_reply();
	    break;
	case 'Q':
	    if (equal(p, "StartNoAckMode")) { reply = "OK"; switch_no_ack = 1; }
	    break;
	case 'v':
	    if (equal(p, "Cont?")) reply = "vCont;c;s";
	    else if (equal(p, "Cont;c") || equal(p, "Cont;c:1") ||
		     equal(p, "Cont;s") || equal(p, "Cont;s:1")) {
		if (resume(p[5] == 's', "")) reply = "E01";
		else { action = 1; awaiting_stop = 1; }
	    }
	    break;
	default: break;
	}
	if (action != 1) {
	    if (!reply_size) reply_size = length(reply);
	    if (send_packet(reply, reply_size)) goto out;
	}
	if (switch_no_ack) no_ack = 1;
	if (action) {
	    if (action == 2) { no_ack = 0; awaiting_stop = 0; }
	    result = 0;
	    break;
	}
    }
out:
    for (unsigned int i = 0; i < GDBSTUB_CONTEXTS; i++) {
	if (!(dirty & (1u << i))) continue;
	debug_wrregs(regs[i - (i > GDBSTUB_DEBUG_CONTEXT)], i);
    }
    if (result) {
	no_ack = 0;
	awaiting_stop = 0;
    }
    gdbstub_on_exit();
    return result;
}
