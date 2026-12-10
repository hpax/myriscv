/* Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com> */
#include "test.h"
#include "../../gdb/gdbstub.h"

extern char gdbstub_after_break[];
static char incoming[1024], outgoing[256];
static size_t in_len, in_pos, out_len;
static const char *expected[32];
static unsigned int entry, expected_count, expected_pos;
static const char hex[] = "0123456789abcdef";

#define fail() stop(0xe0000000u | __LINE__)

static void add_command(const char *command, const char *reply)
{
    unsigned int sum = 0;
    incoming[in_len++] = '$';
    while (*command) {
	sum += (unsigned char)*command;
	incoming[in_len++] = *command++;
    }
    incoming[in_len++] = '#';
    incoming[in_len++] = hex[(sum >> 4) & 15];
    incoming[in_len++] = hex[sum & 15];
    if (reply) {
	incoming[in_len++] = '+';
	expected[expected_count++] = reply;
    }
}

void gdbstub_on_entry(void)
{
    in_len = in_pos = out_len = expected_count = expected_pos = 0;
    if (++entry == 1) {
	add_command("?", "S05");
	add_command("pa", "44332211");
	add_command("p26", "10325476");
	add_command("p100", "26594131");
	add_command("P26=01efcdab", "OK");
	add_command("P100=21436587", "OK");
	add_command("Pa=bebafeca", "OK");
	add_command("P10c=04000000", "OK");
	char command[] = "P20=00000000";
	uint32_t pc = (uint32_t)(uintptr_t)gdbstub_after_break;
	for (unsigned int i = 0; i < 4; i++) {
	    unsigned int b = (pc >> (i * 8)) & 255;
	    command[4 + i * 2] = hex[b >> 4];
	    command[5 + i * 2] = hex[b & 15];
	}
	add_command(command, "OK");
	add_command("s", 0);
    } else if (entry == 2) {
	incoming[in_len++] = '+';
	expected[expected_count++] = "S05";
	add_command("pa", "bebafeca");
	add_command("p8", "02000000");
	add_command("c", 0);
    } else fail();
}

void gdbstub_on_exit(void)
{
    if (expected_pos != expected_count || in_pos != in_len || out_len)
	fail();
}

int gdbstub_test_result(void) { return entry != 2; }

int gdbstub_read(void *data, size_t size)
{
    if (!size || in_pos == in_len) {
	stop(0xd0000000 | (entry << 24) | (expected_pos << 16) |
	     (expected_count << 8) | (in_pos & 255));
    }
    *(char *)data = incoming[in_pos++];
    return 1;
}

int gdbstub_write(const void *data, size_t size)
{
    const char *p = data;
    for (size_t i = 0; i < size; i++) {
	char c = p[i];
	if (!out_len && c == '+') continue;
	if (out_len >= sizeof(outgoing) - 1) fail();
	outgoing[out_len++] = c;
	if (out_len >= 3 && outgoing[out_len - 3] == '#') {
	    if (expected_pos == expected_count || outgoing[0] != '$')
		stop(0xb0000000 | (expected_count << 16) | (expected_pos << 8) |
		     (unsigned char)outgoing[0]);
	    outgoing[out_len - 3] = 0;
	    const char *want = expected[expected_pos++];
	    const char *actual = outgoing + 1;
	    while (*want && *want == *actual) want++, actual++;
	    if (*want || *actual) fail();
	    out_len = 0;
	}
    }
    return (int)size;
}
