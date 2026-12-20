#include "gb.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Runs selected cartridge routines against synthetic WRAM, with no save loaded. */
static GB_registers_t *set_entry(GB_gameboy_t *gb, unsigned bank, unsigned entry)
{
    GB_registers_t *registers = GB_get_registers(gb);
    GB_write_memory(gb, 0x2000, bank);
    registers->sp = 0xdffe;
    GB_write_memory(gb, 0xdffe, 0);
    GB_write_memory(gb, 0xdfff, 0xc0);
    registers->pc = entry;
    return registers;
}

static int execute(GB_gameboy_t *gb, unsigned bank, unsigned entry, unsigned stop)
{
    GB_registers_t *registers = set_entry(gb, bank, entry);
    for (unsigned i = 0; i < 2000000; i++) {
        if (registers->pc == stop) return 0;
        GB_run(gb);
    }
    fprintf(stderr, "Routine %04x failed to reach %04x (at %04x)\n", entry, stop, registers->pc);
    return 1;
}

static GB_gameboy_t *open_game(const char *rom)
{
    GB_gameboy_t *gb = GB_init(GB_alloc(), GB_MODEL_CGB_E);
    if (GB_load_rom(gb, rom) != 0) {
        fprintf(stderr, "Cannot load ROM: %s\n", rom);
        GB_free(gb);
        GB_dealloc(gb);
        return NULL;
    }
    GB_set_turbo_mode(gb, true, true);
    GB_set_rendering_disabled(gb, true);
    GB_debugger_set_disabled(gb, true);
    GB_set_async_input_callback(gb, NULL);
    GB_write_memory(gb, 0xff50, 1);
    GB_write_memory(gb, 0xffff, 0);
    GB_write_memory(gb, 0xff70, 1);
    for (unsigned address = 0xc000; address < 0xe000; address++) GB_write_memory(gb, address, 0);
    for (unsigned address = 0xff80; address < 0xffff; address++) GB_write_memory(gb, address, 0);
    size_t ram_size;
    void *ram = GB_get_direct_access(gb, GB_DIRECT_ACCESS_CART_RAM, &ram_size, NULL);
    if (ram) memset(ram, 0, ram_size);
    return gb;
}

static int configure(GB_gameboy_t *gb, FILE *input, unsigned *stop)
{
    char line[128];
    int result = 0;
    while (fgets(line, sizeof(line), input)) {
        unsigned a, b, c;
        if (sscanf(line, "poke %x %x", &a, &b) == 2) {
            GB_write_memory(gb, a, b);
        }
        else if (sscanf(line, "hl %x", &a) == 1) {
            GB_get_registers(gb)->hl = a;
        }
        else if (sscanf(line, "bc %x", &a) == 1) {
            GB_get_registers(gb)->bc = a;
        }
        else if (sscanf(line, "de %x", &a) == 1) {
            GB_get_registers(gb)->de = a;
        }
        else if (sscanf(line, "dump %x %x", &a, &b) == 2) {
            for (unsigned i = 0; i < b; i++) printf("%02x", GB_read_memory(gb, a + i));
            putchar('\n');
        }
        else if (sscanf(line, "link %x %x %x", &a, &b, &c) == 3 && stop) {
            GB_registers_t *registers = set_entry(gb, a, 0xff80);
            registers->pc = 0xff80;
            GB_write_memory(gb, 0xff80, 0xfb); /* ei */
            GB_write_memory(gb, 0xff81, 0xc3); /* jp entry */
            GB_write_memory(gb, 0xff82, b & 0xff);
            GB_write_memory(gb, 0xff83, b >> 8);
            *stop = c;
        }
        else if (sscanf(line, "run %x %x %x", &a, &b, &c) == 3) {
            result = execute(gb, a, b, c);
            if (result) break;
        }
        else {
            fprintf(stderr, "Invalid instruction: %s", line);
            result = 1;
            break;
        }
    }
    return result;
}

typedef struct {
    GB_gameboy_t *gb;
    GB_gameboy_t *peer;
    unsigned long long ticks;
    unsigned stop;
    unsigned bits, out, in;
    bool pending;
    unsigned player;
} Endpoint;

static void bit_start(GB_gameboy_t *gb, bool outgoing)
{
    Endpoint *endpoint = GB_get_user_data(gb);
    endpoint->pending = outgoing;
}

static bool bit_end(GB_gameboy_t *gb)
{
    Endpoint *endpoint = GB_get_user_data(gb);
    bool incoming = GB_serial_get_data_bit(endpoint->peer);
    GB_serial_set_data_bit(endpoint->peer, endpoint->pending);
    endpoint->out = (endpoint->out << 1) | endpoint->pending;
    endpoint->in = (endpoint->in << 1) | incoming;
    if (++endpoint->bits == 8) {
        printf("%llu,%u,%02x,%02x\n", endpoint->ticks, endpoint->player, endpoint->out, endpoint->in);
        endpoint->bits = endpoint->out = endpoint->in = 0;
    }
    return incoming;
}

static int pair(char **args)
{
    Endpoint sides[2] = {0};
    int result = 1;
    for (unsigned i = 0; i < 2; i++) {
        Endpoint *endpoint = &sides[i];
        endpoint->gb = open_game(args[2 * i]);
        if (!endpoint->gb) goto cleanup;

        FILE *input = fopen(args[2 * i + 1], "r");
        if (!input) {
            perror(args[2 * i + 1]);
            goto cleanup;
        }
        int error = configure(endpoint->gb, input, &endpoint->stop);
        fclose(input);
        if (error || !endpoint->stop) goto cleanup;
        endpoint->player = i + 1;
    }
    for (unsigned i = 0; i < 2; i++) {
        Endpoint *endpoint = &sides[i];
        endpoint->peer = sides[1 - i].gb;
        GB_set_user_data(endpoint->gb, endpoint);
        GB_set_serial_transfer_bit_start_callback(endpoint->gb, bit_start);
        GB_set_serial_transfer_bit_end_callback(endpoint->gb, bit_end);
    }
    puts("ticks,clock,outgoing,incoming");
    for (unsigned i = 0; i < 8000000; i++) {
        bool a_done = GB_get_registers(sides[0].gb)->pc == sides[0].stop;
        bool b_done = GB_get_registers(sides[1].gb)->pc == sides[1].stop;
        if (a_done && b_done) {
            result = 0;
            break;
        }
        Endpoint *active = &sides[a_done || (!b_done && sides[1].ticks < sides[0].ticks)];
        active->ticks += GB_run(active->gb);
    }
    if (result) {
        fprintf(stderr, "Pair did not reach both exchange checkpoints (PCs %04x %04x)\n",
                GB_get_registers(sides[0].gb)->pc, GB_get_registers(sides[1].gb)->pc);
    }
cleanup:
    for (unsigned i = 0; i < 2; i++) {
        if (sides[i].gb) {
            GB_free(sides[i].gb);
            GB_dealloc(sides[i].gb);
        }
    }
    return result;
}

int main(int argc, char **argv)
{
    if (argc == 5) return pair(argv + 1);
    if (argc != 2) {
        fprintf(stderr, "Usage: sameboy_probe ROM < instructions | ROM1 SETUP1 ROM2 SETUP2\n");
        return 2;
    }
    GB_gameboy_t *gb = open_game(argv[1]);
    if (!gb) return 1;
    int result = configure(gb, stdin, NULL);
    GB_free(gb);
    GB_dealloc(gb);
    return result;
}
