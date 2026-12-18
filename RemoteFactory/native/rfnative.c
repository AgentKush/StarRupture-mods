/*
 * rfnative.dll -- RemoteFactory's native helper. READ-ONLY: it changes nothing in the game.
 *
 * rf_recipe reads a machine's recipe the way the game does (read from the PDB and disassembly,
 * 2026-12-17; docs\REMOTEFACTORY.md):
 *   ACrPlayerControllerBase::ServerSetCraftingMultiplier_Implementation builds an FCrCraftingView
 *   { FMassEntityHandle Entity (+0x0), WorldContextObject = the player controller (+0x8),
 *     ICrCraftingInterface* CachedObject (+0x10) }.
 *   TCrBuildingView<ICrCraftingInterface>::GetFragment<FCrCraftingFragment> (rva 0x7775470) needs only
 *   Entity (Index and SerialNumber non-zero, else an ensure) and WorldContextObject (non-null, else a
 *   verify); it calls WorldContextObject->GetWorld (vtable +0x180), checks IsEntityValid and returns the
 *   fragment, or 0 for an invalid entity. CachedObject is not read.
 *   FCrCraftingFragment: SelectedRecipe (+0x0), CurrentRecipe (+0x8), both UCrItemRecipeData*.
 *   FCrCraftingView::GetCurrentRecipe (rva 0x779CA10) returns fragment->CurrentRecipe.
 *   The machine's entity handle: UCrMassActorComponent::EntityHandle (+0xC8), from the actor's
 *   MassActorComponent.
 *
 * Loaded from Lua with package.loadlib(path, "rf_recipe"). UE4SS 4.0.0 doesn't export the Lua C API, so
 * the API functions are found by their RVAs in UE4SS.pdb (v4.0.0, byte-identical to the game's UE4SS.dll;
 * the same RVAs AutoFactory's afrotate.dll uses). Every address is checked against the bytes in the
 * files on disk before anything is called: on a mismatch it calls nothing.
 *
 * Lua: status, selected, current, collection = rf_recipe(massActorComponentAddress, playerControllerAddress,
 *                                                       craftComponentAddress)
 *   collection: the machine's UCrItemRecipeCollection (GetCraftingParams; see below), 0 if not read,
 *   -3 no entity manager, -4 exception
 *   nothing returned: UE4SS.dll isn't the expected build (nothing called)
 *   status  1: read; selected/current are UCrItemRecipeData addresses (0 = none)
 *   status  0: the machine's entity isn't valid (no fragment)
 *   status -2: the game exe isn't the expected build (nothing called)
 *   status -3: an address was 0, or the entity handle is empty (nothing called)
 *   status -4: an exception inside the read (caught)
 */
#include <windows.h>
#include <string.h>

typedef struct lua_State lua_State;
typedef long long lua_Integer;
typedef lua_Integer (*lua_tointegerx_t)(lua_State*, int, int*);
typedef void (*lua_pushinteger_t)(lua_State*, lua_Integer);

#define RVA_TOINTEGERX 0xC74910
#define RVA_PUSHINTEGER 0xC73C20
#define RVA_GETFRAGMENT 0x7775470
#define RVA_GETCRAFTINGPARAMS 0x743C6C0
#define RVA_ISRECIPEUNLOCKED 0x7866340
#define ENTITY_HANDLE 0xC8
#define ENTITY_MANAGER 0xD8
static const unsigned char K_GETCRAFTINGPARAMS[16] = {0x48,0x89,0x5C,0x24,0x10,0x57,0x48,0x83,0xEC,0x50,0x48,0x8B,0x99,0xA0,0x00,0x00};
static const unsigned char K_ISRECIPEUNLOCKED[16] = {0x48,0x89,0x5C,0x24,0x18,0x57,0x48,0x83,0xEC,0x20,0x80,0xB9,0xE0,0x04,0x00,0x00};
typedef void* (*get_params_t)(void* craftComponent);
typedef unsigned char (*is_unlocked_t)(void* owner, void* recipe);

static const unsigned char K_TOINTEGERX[16] = {0x40,0x53,0x48,0x83,0xEC,0x20,0x49,0x8B,0xD8,0x48,0xC7,0x44,0x24,0x40,0x00,0x00};
static const unsigned char K_PUSHINTEGER[16] = {0x48,0x89,0x5C,0x24,0x08,0x57,0x48,0x83,0xEC,0x20,0x48,0x8B,0xDA,0x48,0x8B,0xF9};
static const unsigned char K_GETFRAGMENT[16] = {0x40,0x53,0x48,0x83,0xEC,0x30,0x83,0x39,0x00,0x48,0x8B,0xD9,0x0F,0x84,0x90,0x00};

typedef struct { int Index; int SerialNumber; void* WorldContextObject; void* CachedObject; } CraftingView;
typedef void* (*get_fragment_t)(const CraftingView*);

static int read_handle(unsigned long long comp, int out[2])
{
    __try { memcpy(out, (void*)(comp + ENTITY_HANDLE), 8); return 1; }
    __except (EXCEPTION_EXECUTE_HANDLER) { return 0; }
}

static int read_recipes(get_fragment_t fn, const CraftingView* view, int* found, unsigned long long out[2])
{
    __try {
        unsigned char* frag = (unsigned char*)fn(view);
        *found = frag != NULL;
        if (frag) { out[0] = *(unsigned long long*)(frag + 0x0); out[1] = *(unsigned long long*)(frag + 0x8); }
        return 1;
    }
    __except (EXCEPTION_EXECUTE_HANDLER) { return 0; }
}

static int read_u64(unsigned long long at, unsigned long long* out)
{
    __try { *out = *(unsigned long long*)at; return 1; }
    __except (EXCEPTION_EXECUTE_HANDLER) { return 0; }
}

static int call_params(get_params_t fn, void* craft, unsigned long long* out)
{
    __try { *out = (unsigned long long)fn(craft); return 1; }
    __except (EXCEPTION_EXECUTE_HANDLER) { return 0; }
}

static int call_unlocked(is_unlocked_t fn, void* owner, void* recipe, int* out)
{
    __try { *out = fn(owner, recipe) ? 1 : 0; return 1; }
    __except (EXCEPTION_EXECUTE_HANDLER) { return 0; }
}

__declspec(dllexport) int rf_recipe(lua_State* L)
{
    unsigned char* ue = (unsigned char*)GetModuleHandleW(L"UE4SS.dll");
    unsigned char* game = (unsigned char*)GetModuleHandleW(NULL);
    if (!ue || !game) return 0;
    if (memcmp(ue + RVA_TOINTEGERX, K_TOINTEGERX, 16) || memcmp(ue + RVA_PUSHINTEGER, K_PUSHINTEGER, 16))
        return 0;
    {
        lua_tointegerx_t tointegerx = (lua_tointegerx_t)(ue + RVA_TOINTEGERX);
        lua_pushinteger_t pushinteger = (lua_pushinteger_t)(ue + RVA_PUSHINTEGER);
        unsigned long long comp = (unsigned long long)tointegerx(L, 1, NULL);
        unsigned long long pc = (unsigned long long)tointegerx(L, 2, NULL);
        int handle[2] = {0, 0}, found = 0;
        unsigned long long rec[2] = {0, 0};
        CraftingView view;

        if (memcmp(game + RVA_GETFRAGMENT, K_GETFRAGMENT, 16)) { pushinteger(L, -2); return 1; }
        if (!comp || !pc || !read_handle(comp, handle) || !handle[0] || !handle[1]) { pushinteger(L, -3); return 1; }
        view.Index = handle[0];
        view.SerialNumber = handle[1];
        view.WorldContextObject = (void*)pc;
        view.CachedObject = NULL;
        if (!read_recipes((get_fragment_t)(game + RVA_GETFRAGMENT), &view, &found, rec)) { pushinteger(L, -4); return 1; }
        pushinteger(L, found ? 1 : 0);
        pushinteger(L, (lua_Integer)rec[0]);
        pushinteger(L, (lua_Integer)rec[1]);
        {
            /* 4th result: the machine's recipe collection, as UCrCraftingComponent::GetAllowedRecipes finds it
             * (GetCraftingParams(component)->first field). Only for a valid entity (GetFragment found it) with a
             * non-null EntityManager (GetCraftingParams verifies that), and only when arg 3 is given. */
            unsigned long long craft = (unsigned long long)tointegerx(L, 3, NULL);
            lua_Integer col = 0;
            if (found && craft && !memcmp(game + RVA_GETCRAFTINGPARAMS, K_GETCRAFTINGPARAMS, 16)) {
                unsigned long long mgr = 0;
                if (read_u64(comp + ENTITY_MANAGER, &mgr) && mgr) {
                    unsigned long long params = 0;
                    if (call_params((get_params_t)(game + RVA_GETCRAFTINGPARAMS), (void*)craft, &params) && params) {
                        unsigned long long c = 0;
                        if (read_u64(params, &c)) col = (lua_Integer)c; else col = -4;
                    }
                } else col = -3;
            }
            pushinteger(L, col);
        }
        return 4;
    }
}

/* Lua: status, unlocked = rf_unlocked(recipeOwnerAddress, recipeAddress)
 *   ACrCraftingRecipeOwner::IsRecipeUnlocked (const; no asserts; a null recipe gives false). The game's recipe
 *   window (FCrCraftingRecipeSelectionViewModel::UpdateRecipes) asks this for every recipe it lists.
 *   status 1 read (unlocked 1/0); -2 game exe changed; -3 an address 0; -4 exception (caught). */
__declspec(dllexport) int rf_unlocked(lua_State* L)
{
    unsigned char* ue = (unsigned char*)GetModuleHandleW(L"UE4SS.dll");
    unsigned char* game = (unsigned char*)GetModuleHandleW(NULL);
    if (!ue || !game) return 0;
    if (memcmp(ue + RVA_TOINTEGERX, K_TOINTEGERX, 16) || memcmp(ue + RVA_PUSHINTEGER, K_PUSHINTEGER, 16))
        return 0;
    {
        lua_tointegerx_t tointegerx = (lua_tointegerx_t)(ue + RVA_TOINTEGERX);
        lua_pushinteger_t pushinteger = (lua_pushinteger_t)(ue + RVA_PUSHINTEGER);
        unsigned long long owner = (unsigned long long)tointegerx(L, 1, NULL);
        unsigned long long recipe = (unsigned long long)tointegerx(L, 2, NULL);
        int r = 0;
        if (memcmp(game + RVA_ISRECIPEUNLOCKED, K_ISRECIPEUNLOCKED, 16)) { pushinteger(L, -2); return 1; }
        if (!owner || !recipe) { pushinteger(L, -3); return 1; }
        if (!call_unlocked((is_unlocked_t)(game + RVA_ISRECIPEUNLOCKED), (void*)owner, (void*)recipe, &r)) { pushinteger(L, -4); return 1; }
        pushinteger(L, 1);
        pushinteger(L, r);
        return 2;
    }
}
