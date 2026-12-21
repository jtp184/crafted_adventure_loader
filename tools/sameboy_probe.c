#include "gb.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Runs selected cartridge routines against synthetic WRAM, with no save loaded. */
static GB_registers_t *set_entry(GB_gameboy_t *gb, unsigned bank, unsigned entry, unsigned stack)
{
    GB_registers_t *registers = GB_get_registers(gb);
    GB_write_memory(gb, 0x2000, bank);
    registers->sp = stack;
    GB_write_memory(gb, stack, 0);
    GB_write_memory(gb, stack + 1, 0xc0);
    registers->pc = entry;
    return registers;
}

static int execute(GB_gameboy_t *gb, unsigned bank, unsigned entry, unsigned stop, unsigned stack)
{
    GB_registers_t *registers = set_entry(gb, bank, entry, stack);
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

enum {
    FRAME_TICKS = 140448,
    PRESS_TICKS = 2 * FRAME_TICKS,
    RELEASE_TICKS = 3 * FRAME_TICKS,
    CHOOSE_SLOT = 256,
    DECIDE_TRADE,
    JUMP = 0x10000
};

typedef struct {
    unsigned bank, address, mask, delay_frames;
} Input;

typedef struct {
    Input inputs[64];
    unsigned count, next, repeat;
    Input watches[8];
    unsigned watch_count;
    unsigned dump, dump_size;
    unsigned cursor, cursor_base, stack;
    Input exit_menu, exit_stop, forget_move;
    unsigned new_move, hm_moves;
    unsigned save_bank, save_address, save_size;
    char battery_path[512];
} Script;

static int configure(GB_gameboy_t *gb, FILE *input, Input *stop, Script *script)
{
    char line[528];
    int result = 0;
    unsigned stack = 0xdffe;
    while (fgets(line, sizeof(line), input)) {
        unsigned a, b, c, d = 0;
        if (sscanf(line, "poke %x %x", &a, &b) == 2) {
            GB_write_memory(gb, a, b);
        }
        else if (sscanf(line, "stack %x", &a) == 1) {
            stack = a;
        }
        else if (sscanf(line, "af %x", &a) == 1) {
            GB_get_registers(gb)->af = a;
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
        else if (script && sscanf(line, "key %x %x %x %u", &a, &b, &c, &d) >= 3 && script->count < 64) {
            script->inputs[script->count++] = (Input){a, b, c, d};
        }
        else if (script && sscanf(line, "choose %x %x", &a, &b) == 2 && script->count < 64) {
            script->inputs[script->count++] = (Input){a, b, CHOOSE_SLOT, 0};
        }
        else if (script && sscanf(line, "confirm %x %x", &a, &b) == 2 && script->count < 64) {
            script->inputs[script->count++] = (Input){a, b, DECIDE_TRADE, 0};
        }
        else if (script && sscanf(line, "repeat %u", &a) == 1 && a < 64) {
            script->repeat = a;
        }
        else if (script && sscanf(line, "cursor %x %u", &a, &b) == 2) {
            script->cursor = a;
            script->cursor_base = b;
        }
        else if (script && sscanf(line, "move %x %x %x %x", &a, &b, &c, &d) == 4) {
            script->forget_move = (Input){a, b, 0, 0};
            script->new_move = c;
            script->hm_moves = d;
        }
        else if (script && sscanf(line, "leave %x %x %x", &a, &b, &c) == 3) {
            script->exit_menu = (Input){a, b, 0, 0};
            script->exit_stop = (Input){a, c, 0, 0};
        }
        else if (script && sscanf(line, "jump %x %x %x", &a, &b, &c) == 3 && script->count < 64) {
            script->inputs[script->count++] = (Input){a, b, JUMP + c, 0};
        }
        else if (script && sscanf(line, "watch %x %x", &a, &b) == 2 && script->watch_count < 8) {
            script->watches[script->watch_count++] = (Input){a, b, 0, 0};
        }
        else if (script && sscanf(line, "result %x %x", &a, &b) == 2) {
            script->dump = a;
            script->dump_size = b;
        }
        else if (script && sscanf(line, "battery %x %x %x", &a, &b, &c) == 3) {
            script->save_bank = a;
            script->save_address = b;
            script->save_size = c;
        }
        else if (script && sscanf(line, "save_battery %511[^\n]", script->battery_path) == 1) {
            continue;
        }
        else if (strncmp(line, "load_battery ", 13) == 0) {
            line[strcspn(line, "\n")] = '\0';
            if (GB_load_battery(gb, line + 13) != 0) {
                fprintf(stderr, "Cannot load battery: %s\n", line + 13);
                return 1;
            }
        }
        else if (sscanf(line, "link %x %x %x", &a, &b, &c) == 3 && stop) {
            // Use WRAM for the four-byte trampoline. HRAM holds the game's OAM DMA routine.
            set_entry(gb, a, 0xc004, stack);
            GB_write_memory(gb, 0xc004, 0xfb); /* ei */
            GB_write_memory(gb, 0xc005, 0xc3); /* jp entry */
            GB_write_memory(gb, 0xc006, b & 0xff);
            GB_write_memory(gb, 0xc007, b >> 8);
            if (script) script->stack = stack;
            *stop = (Input){c < 0x4000 || c >= 0x8000 ? 0 : a, c, 0, 0};
        }
        else if (sscanf(line, "run %x %x %x", &a, &b, &c) == 3) {
            result = execute(gb, a, b, c, stack);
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
    Input stop;
    unsigned bits, out, in;
    bool pending;
    unsigned player;
    unsigned key_mask, delayed_key;
    unsigned awaiting;
    unsigned jump_bank, jump_entry;
    unsigned long long next_key_toggle, delayed_key_at;
    bool key_down;
    bool leaving, choosing_move;
    GB_registers_t move_registers;
    Script script;
} Endpoint;

static bool at_checkpoint(GB_gameboy_t *gb, uint16_t address, Input point)
{
    if (address != point.address) return false;
    if (address < 0x4000 || address >= 0x8000) return point.bank == 0;

    uint16_t bank;
    GB_get_direct_access(gb, GB_DIRECT_ACCESS_ROM, NULL, &bank);
    return bank == point.bank;
}

static void set_keys(Endpoint *endpoint, unsigned mask)
{
    endpoint->key_mask = mask;
    endpoint->key_down = mask != 0;
    endpoint->next_key_toggle = endpoint->ticks + PRESS_TICKS;
    GB_set_key_mask(endpoint->gb, mask);
}

static void scripted_input(GB_gameboy_t *gb, uint16_t address, uint8_t opcode)
{
    (void)opcode;
    Endpoint *endpoint = GB_get_user_data(gb);
    Script *script = &endpoint->script;
    if (endpoint->leaving) return;
    if (script->forget_move.address && at_checkpoint(gb, address, script->forget_move)) {
        endpoint->move_registers = *GB_get_registers(gb);
        endpoint->choosing_move = true;
        set_keys(endpoint, 0);
        return;
    }
    if (script->next < script->count && at_checkpoint(gb, address, script->inputs[script->next])) {
        Input input = script->inputs[script->next++];
        unsigned mask = input.mask;
        if (mask >= JUMP) {
            endpoint->jump_bank = input.bank;
            endpoint->jump_entry = mask - JUMP;
            set_keys(endpoint, 0);
        }
        else if (mask >= CHOOSE_SLOT) {
            endpoint->awaiting = mask;
            set_keys(endpoint, 0);
        }
        else {
            fprintf(stderr, "input %u,%04x,%02x\n", endpoint->player, address, mask);
            if (input.delay_frames) {
                set_keys(endpoint, 0);
                endpoint->delayed_key = mask;
                endpoint->delayed_key_at = endpoint->ticks + (unsigned long long)input.delay_frames * FRAME_TICKS;
            }
            else {
                set_keys(endpoint, mask);
            }
        }
    }
    for (unsigned i = 0; i < script->watch_count; i++) {
        if (at_checkpoint(gb, address, script->watches[i])) fprintf(stderr, "watch %u,%04x\n", endpoint->player, address);
    }
}

static bool finished(Endpoint *endpoint)
{
    uint16_t pc = GB_get_registers(endpoint->gb)->pc;
    if (endpoint->leaving) return at_checkpoint(endpoint->gb, pc, endpoint->script.exit_stop);

    return endpoint->script.next == endpoint->script.count &&
           at_checkpoint(endpoint->gb, pc, endpoint->stop);
}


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
        if (!endpoint->script.cursor) {
            printf("%llu,%u,%02x,%02x\n", endpoint->ticks, endpoint->player, endpoint->out, endpoint->in);
        }
        endpoint->bits = endpoint->out = endpoint->in = 0;
    }
    return incoming;
}

static bool dump_party(Endpoint *endpoint)
{
    Script *script = &endpoint->script;
    if (script->dump_size) {
        fprintf(stderr, "party %u,", endpoint->player);
        for (unsigned j = 0; j < script->dump_size; j++) {
            fprintf(stderr, "%02x", GB_read_memory(endpoint->gb, script->dump + j));
        }
        fputc('\n', stderr);
    }
    if (script->save_size) {
        size_t size;
        uint8_t *ram = GB_get_direct_access(endpoint->gb, GB_DIRECT_ACCESS_CART_RAM, &size, NULL);
        size_t offset = script->save_bank * 0x2000 + (script->save_address & 0x1fff);
        if (!ram || offset + script->save_size > size) return false;

        fprintf(stderr, "save %u,", endpoint->player);
        for (unsigned j = 0; j < script->save_size; j++) fprintf(stderr, "%02x", ram[offset + j]);
        fputc('\n', stderr);
    }
    return true;
}

/* Both emulators pause at a menu boundary while the browser supplies its decision. */
static int resume_trade(Endpoint sides[2])
{
    unsigned gate = sides[0].awaiting;
    if (gate != sides[1].awaiting) return -1;

    if (gate == CHOOSE_SLOT) {
        if (!dump_party(&sides[0]) || !dump_party(&sides[1])) return -1;
        fputs("gate choose\n", stderr);
    }
    else {
        fputs("gate decide\n", stderr);
    }
    fflush(stderr);

    char line[64];
    if (!fgets(line, sizeof(line), stdin) || strcmp(line, "quit\n") == 0) return 0;
    bool cancel = false;
    bool leave = gate == CHOOSE_SLOT && strcmp(line, "leave\n") == 0;
    if (leave) {
        if (!sides[0].script.exit_stop.address || !sides[1].script.exit_stop.address) return -1;
    }
    else if (gate == CHOOSE_SLOT) {
        unsigned slots[2];
        if (sscanf(line, "slots %u %u", &slots[0], &slots[1]) != 2) return -1;
        for (unsigned i = 0; i < 2; i++) {
            Endpoint *endpoint = &sides[i];
            unsigned count = GB_read_memory(endpoint->gb, endpoint->script.dump);
            if (!endpoint->script.cursor || slots[i] >= count) return -1;
            GB_write_memory(endpoint->gb, endpoint->script.cursor, slots[i] + endpoint->script.cursor_base);
        }
    }
    else if (strcmp(line, "cancel\n") == 0) {
        cancel = true;
    }
    else if (strcmp(line, "confirm\n") != 0) {
        return -1;
    }

    for (unsigned i = 0; i < 2; i++) {
        Endpoint *endpoint = &sides[i];
        endpoint->awaiting = 0;
        endpoint->leaving = leave;
        if (leave) {
            GB_get_registers(endpoint->gb)->pc = endpoint->script.exit_menu.address;
        }
        set_keys(endpoint, cancel && i == 1 ? 0x20 : 0x10);
        if (gate == DECIDE_TRADE) endpoint->script.next = endpoint->script.repeat;
    }
    return 1;
}

static bool is_hm(Endpoint *endpoint, unsigned move)
{
    unsigned table = endpoint->script.hm_moves;
    for (unsigned i = 0; i < 8; i++) {
        unsigned hm = GB_read_memory(endpoint->gb, table + i);
        if (hm == 0xff) break;
        if (hm == move) return true;
    }
    return false;
}

static int resume_move(Endpoint *endpoint)
{
    GB_gameboy_t *gb = endpoint->gb;
    GB_registers_t *registers = GB_get_registers(gb);
    *registers = endpoint->move_registers;
    unsigned moves = registers->hl - 4;
    unsigned known[4], allowed = 0;
    for (unsigned i = 0; i < 4; i++) {
        known[i] = GB_read_memory(gb, moves + i);
        if (!is_hm(endpoint, known[i])) allowed |= 1 << i;
    }
    fprintf(stderr, "gate move %u %u %x %u %u %u %u\n", endpoint->player,
            GB_read_memory(gb, endpoint->script.new_move), allowed, known[0], known[1], known[2], known[3]);
    fflush(stderr);

    char line[64];
    if (!fgets(line, sizeof(line), stdin) || strcmp(line, "quit\n") == 0) return 0;

    // Return the browser selection through the ROM menu's normal ABI.
    // The stock caller applies the move and PP or asks to abandon learning.
    if (strcmp(line, "skip\n") == 0) {
        registers->af |= 0x10;
    }
    else {
        unsigned slot;
        if (sscanf(line, "move %u", &slot) != 1 || slot >= 4 || !(allowed & (1 << slot))) return -1;

        registers->hl = moves + slot;
        registers->af = (known[slot] << 8) | 0x20;
    }
    registers->pc = GB_read_memory(gb, registers->sp) | (GB_read_memory(gb, registers->sp + 1) << 8);
    registers->sp += 2;
    endpoint->choosing_move = false;
    set_keys(endpoint, 0x10);
    return 1;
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
        int error = configure(endpoint->gb, input, &endpoint->stop, &endpoint->script);
        fclose(input);
        if (error || !endpoint->stop.address) goto cleanup;
        endpoint->player = i + 1;
    }
    for (unsigned i = 0; i < 2; i++) {
        Endpoint *endpoint = &sides[i];
        endpoint->peer = sides[1 - i].gb;
        GB_set_user_data(endpoint->gb, endpoint);
        if (endpoint->script.count || endpoint->script.watch_count) {
            GB_set_execution_callback(endpoint->gb, scripted_input);
        }
        GB_set_serial_transfer_bit_start_callback(endpoint->gb, bit_start);
        GB_set_serial_transfer_bit_end_callback(endpoint->gb, bit_end);
    }
    puts("ticks,clock,outgoing,incoming");
    unsigned budget = (sides[0].script.count || sides[1].script.count) ? 300000000 : 8000000;
    for (unsigned i = 0; i < budget; i++) {
        if (sides[0].awaiting && sides[1].awaiting) {
            int resumed = resume_trade(sides);
            if (resumed <= 0) {
                result = resumed < 0;
                break;
            }
            i = 0;
        }
        bool a_done = finished(&sides[0]);
        bool b_done = finished(&sides[1]);
        if (a_done && b_done) {
            result = 0;
            break;
        }
        bool a_paused = a_done || sides[0].awaiting;
        bool b_paused = b_done || sides[1].awaiting;
        if (a_paused && b_paused) break;
        Endpoint *active = &sides[a_paused || (!b_paused && sides[1].ticks < sides[0].ticks)];
        if (active->delayed_key_at && active->ticks >= active->delayed_key_at) {
            set_keys(active, active->delayed_key);
            active->delayed_key_at = 0;
        }
        if (active->key_mask && active->ticks >= active->next_key_toggle) {
            active->key_down = !active->key_down;
            active->next_key_toggle = active->ticks + (active->key_down ? PRESS_TICKS : RELEASE_TICKS);
            GB_set_key_mask(active->gb, active->key_down ? active->key_mask : 0);
        }
        active->ticks += GB_run(active->gb);
        if (active->choosing_move) {
            int resumed = resume_move(active);
            if (resumed <= 0) {
                result = resumed < 0;
                break;
            }
            i = 0;
        }
        if (active->jump_entry) {
            set_entry(active->gb, active->jump_bank, active->jump_entry, active->script.stack);
            active->jump_entry = 0;
        }
    }
    if (result) {
        fprintf(stderr, "Pair did not reach both exchange checkpoints (PCs %04x %04x)\n",
                GB_get_registers(sides[0].gb)->pc, GB_get_registers(sides[1].gb)->pc);
    }
    if (result) {
        for (unsigned i = 0; i < 2; i++) {
            fprintf(stderr, "endpoint %u after %llu ticks: %u of %u inputs\n", i + 1, sides[i].ticks,
                    sides[i].script.next, sides[i].script.count);
        }
    }
    if (!result) {
        for (unsigned i = 0; i < 2; i++) {
            Endpoint *endpoint = &sides[i];
            Script *script = &endpoint->script;
            if (script->battery_path[0] && GB_save_battery(endpoint->gb, script->battery_path) != 0) {
                fprintf(stderr, "Cannot save battery: %s\n", script->battery_path);
                result = 1;
                break;
            }
            if (!dump_party(endpoint)) {
                result = 1;
                break;
            }
        }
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
    int result = configure(gb, stdin, NULL, NULL);
    GB_free(gb);
    GB_dealloc(gb);
    return result;
}
