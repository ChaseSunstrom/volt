struct opts { int level; };
struct row { int cells[3]; };
struct cfg { struct opts *opts; };
static char *err_text(char *out, int code) { out[0] = (char)('0' + code); out[1] = 0; return out; }
static struct row row_of(int n) { struct row r = { { n, n, n } }; return r; }
/* the address of an object that goes when the function it's written in returns */
#define DEFAULT_OPTS (&(struct opts){ .level = 7 })
#define AS_CONST ((const struct opts *)&(struct opts){ .level = 7 })
#define TEXT err_text((char[8]){ 0 }, 4)
#define CONFIG ((struct cfg){ &(struct opts){ 3 } })
#define CELLS row_of(1).cells
/* the same, with arguments */
#define err2str(code) err_text((char[8]){ 0 }, code)
#define scratch(n) __builtin_alloca(n)
