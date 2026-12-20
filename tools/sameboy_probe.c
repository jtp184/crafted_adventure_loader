#include "gb.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Runs selected cartridge routines against synthetic WRAM, with no save loaded. */
static int execute(GB_gameboy_t *gb, unsigned bank, unsigned entry, unsigned stop)
{
    GB_registers_t *registers = GB_get_registers(gb);
    GB_write_memory(gb, 0x2000, bank);
    registers->sp = 0xdffe;
    GB_write_memory(gb, 0xdffe, 0);
    GB_write_memory(gb, 0xdfff, 0xc0);
    registers->pc = entry;
    for (unsigned i = 0; i < 2000000; i++) {
        if (registers->pc == stop) return 0;
        GB_run(gb);
    }
    fprintf(stderr, "Routine %04x failed to reach %04x (at %04x)\n", entry, stop, registers->pc);
    return 1;
}

int main(int argc, char **argv)
{
    if (argc != 2) {
        fprintf(stderr, "Usage: sameboy_probe ROM < instructions\n");
        return 2;
    }
    GB_gameboy_t *gb = GB_init(GB_alloc(), GB_MODEL_CGB_E);
    if (GB_load_rom(gb, argv[1]) != 0) {
        fprintf(stderr, "Cannot load ROM\n");
        GB_free(gb);
        GB_dealloc(gb);
        return 1;
    }
    GB_debugger_set_disabled(gb, true);
    GB_set_async_input_callback(gb, NULL);
    GB_set_turbo_mode(gb, true, true);
    GB_set_rendering_disabled(gb, true);
    GB_write_memory(gb, 0xff50, 1);
    GB_write_memory(gb, 0xffff, 0);
    GB_write_memory(gb, 0xff70, 1);
    for (unsigned address = 0xc000; address < 0xe000; address++) GB_write_memory(gb, address, 0);
    for (unsigned address = 0xff80; address < 0xffff; address++) GB_write_memory(gb, address, 0);
    size_t ram_size;
    void *ram = GB_get_direct_access(gb, GB_DIRECT_ACCESS_CART_RAM, &ram_size, NULL);
    if (ram) memset(ram, 0, ram_size);

    char line[128];
    int result = 0;
    while (fgets(line, sizeof(line), stdin)) {
        unsigned a, b, c;
        if (sscanf(line, "poke %x %x", &a, &b) == 2) {
            GB_write_memory(gb, a, b);
        }
        else if (sscanf(line, "hl %x", &a) == 1) {
            GB_get_registers(gb)->hl = a;
        }
        else if (sscanf(line, "dump %x %x", &a, &b) == 2) {
            for (unsigned i = 0; i < b; i++) printf("%02x", GB_read_memory(gb, a + i));
            putchar('\n');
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
    GB_free(gb);
    GB_dealloc(gb);
    return result;
}
