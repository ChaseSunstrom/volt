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
/* called with a variable, or in a statement expression: the macro's own variables go too */
#define with_level(n) (&(struct opts){ .level = (n) })
#define cells_of(n) ((int[]){ (n), 2 })
#define stated(n) ({ int t_ = (n); &(struct opts){ .level = t_ }; })
#define its_own(n) ({ int t_ = (n); &t_; })
#define its_text(n) ({ char s_[8]; err_text(s_, n); s_; })
#define STATED ({ int t_ = 3; &t_; })
