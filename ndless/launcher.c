/* Stands in for the Ndless SDK's shell scripts where there is no Unix shell (Windows, Android, iOS). One
 * program, copied under each name it answers to: nspire-gcc, nspire-g++, nspire-as, nspire-ld,
 * arm-none-eabi-ld.gold (what -fuse-ld=gold finds), make-prg and nspire-tools. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#ifdef _WIN32
#include <windows.h>
#include <direct.h>
#define SEP ";"
#define EXE ".exe"
#define popen _popen
#define pclose _pclose
#define mkdir(p, m) _mkdir(p)
#else
#include <unistd.h>
#include <sys/wait.h>
#define SEP ":"
#define EXE ""
#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif
#endif

static char sdk[4096];

static char *join(const char *a, const char *b) {
  char *s = malloc(strlen(a) + strlen(b) + 1);
  strcat(strcpy(s, a), b);
  return s;
}

static int run(char **argv) {
#ifdef _WIN32
  /* CreateProcess takes one string: quote each argument the way the C runtime reads it back. */
  size_t n = 1;
  for (int i = 0; argv[i]; i++) n += strlen(argv[i]) * 2 + 3;
  char *line = malloc(n), *p = line;
  for (int i = 0; argv[i]; i++) {
    if (i) *p++ = ' ';
    *p++ = '"';
    int slashes = 0;
    for (const char *c = argv[i]; *c; c++) {
      if (*c == '\\') slashes++;
      else {
        if (*c == '"') { while (slashes-- >= 0) *p++ = '\\'; }
        slashes = 0;
      }
      *p++ = *c;
    }
    while (slashes--) *p++ = '\\';
    *p++ = '"';
  }
  *p = 0;
  STARTUPINFOA si = {sizeof si};
  PROCESS_INFORMATION pi;
  if (!CreateProcessA(NULL, line, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi)) { fprintf(stderr, "can't run %s\n", argv[0]); return 1; }
  WaitForSingleObject(pi.hProcess, INFINITE);
  DWORD code = 1;
  GetExitCodeProcess(pi.hProcess, &code);
  return (int)code;
#else
  pid_t pid = fork();
  if (pid == 0) { execvp(argv[0], argv); perror(argv[0]); _exit(127); }
  int status = 1;
  if (pid < 0 || waitpid(pid, &status, 0) < 0) return 1;
  return WIFEXITED(status) ? WEXITSTATUS(status) : 1;
#endif
}

/* The SDK folder is the one above the folder this program is in. */
static void find_sdk(void) {
#ifdef _WIN32
  GetModuleFileNameA(NULL, sdk, sizeof sdk);
  for (char *c = sdk; *c; c++) if (*c == '\\') *c = '/';
#elif defined(__APPLE__)
  uint32_t size = sizeof sdk;
  if (_NSGetExecutablePath(sdk, &size)) sdk[0] = 0;
#else
  ssize_t n = readlink("/proc/self/exe", sdk, sizeof sdk - 1);
  if (n > 0) sdk[n] = 0;
#endif
  for (int i = 0; i < 2; i++) { char *s = strrchr(sdk, '/'); if (s) *s = 0; }
}

static int exists(const char *path) { struct stat st; return stat(path, &st) == 0; }

int main(int argc, char **argv) {
  find_sdk();
  const char *name = argv[0];
  for (const char *c = argv[0]; *c; c++) if (*c == '/' || *c == '\\') name = c + 1;
  const char *path = getenv("PATH");
  char *env = join("PATH=", join(sdk, join("/bin" SEP, join(sdk, join("/toolchain/install/bin" SEP, path ? path : "")))));
#ifdef _WIN32
  _putenv(env);
#else
  putenv(env);
#endif
  const char *home = getenv("USERPROFILE");
  if (!home) home = getenv("HOME");
  if (!home) home = ".";
  char *dot = join(home, "/.ndless"), *userinc = join(dot, "/include"), *userlib = join(dot, "/lib");

  if (strstr(name, "nspire-tools")) {
    if (argc > 1 && !strcmp(argv[1], "path")) { printf("%s/\n", sdk); return 0; }
    if (argc > 1 && !strcmp(argv[1], "_toolchainpath")) { printf("%s/toolchain/install/bin\n", sdk); return 0; }
    fprintf(stderr, "Usage: nspire-tools path\n");
    return 1;
  }

  if (strstr(name, "make-prg")) {
    if (argc < 3) { fprintf(stderr, "Usage: make-prg in.tns out.tns\n"); return 1; }
    char *info = join("genzehn --info --input \"", join(argv[1], "\""));
    FILE *p = popen(info, "r");
    char line[512];
    int compressed = 0;
    while (p && fgets(line, sizeof line, p)) if (strstr(line, "compressed")) compressed = 1;
    if (!p || pclose(p) != 0) return 1;
    const char *parts[2] = {join(sdk, compressed ? "/tools/zehn_loader/zehn_loader_compressed.tns" : "/tools/zehn_loader/zehn_loader.tns"), argv[1]};
    FILE *out = fopen(argv[2], "wb");
    if (!out) { perror(argv[2]); return 1; }
    for (int i = 0; i < 2; i++) {
      FILE *in = fopen(parts[i], "rb");
      if (!in) { perror(parts[i]); return 1; }
      char buf[8192];
      for (size_t n; (n = fread(buf, 1, sizeof buf, in)) > 0;) fwrite(buf, 1, n, out);
      fclose(in);
    }
    return fclose(out) ? 1 : 0;
  }

  mkdir(dot, 0755);
  char **a = calloc((size_t)argc + 64, sizeof *a);
  int n = 0;

  if (strstr(name, "ld.gold")) {
    int nostdlib = 0, nspireio = 0;
    mkdir(userlib, 0755);
    a[n++] = "arm-none-eabi-ld" EXE;
    a[n++] = "--pic-veneer"; a[n++] = "--emit-relocs"; a[n++] = "-T"; a[n++] = join(sdk, "/system/ldscript"); a[n++] = "-static";
    a[n++] = join(sdk, "/system/crt0.o"); a[n++] = join(sdk, "/system/crti.o");
    for (int i = 1; i < argc; i++) {
      const char *x = argv[i];
      if (!strcmp(x, "-nostdlib")) nostdlib = 1;
      else if (!strcmp(x, "--nspireio")) nspireio = 1;
      else if (!(strstr(x, "crt0") || strstr(x, "crti") || strstr(x, "crtn") || strstr(x, "crtbegin") || strstr(x, "crtend") || !strcmp(x, "-lgcc") || !strcmp(x, "-lc")))
        a[n++] = argv[i];
    }
    if (!nostdlib) {
      static const char *optional[] = {"freetype", "z", "SDL_gfx", "SDL_image", "SDL"};
      for (int i = 0; i < 5; i++)
        if (exists(join(sdk, join("/lib/lib", join(optional[i], ".a"))))) a[n++] = join("-l", optional[i]);
      a[n++] = "--start-group"; a[n++] = "-lnspireio"; a[n++] = "-lstdc++"; a[n++] = "-lndls";
      a[n++] = nspireio ? "-lsyscalls_nspireio" : "-lsyscalls";
      a[n++] = "-lm"; a[n++] = "-lc"; a[n++] = "--end-group"; a[n++] = "-lgcc";
    }
    a[n++] = join(sdk, "/system/crtn.o");
    a[n++] = "-L"; a[n++] = join(sdk, "/lib"); a[n++] = "-L"; a[n++] = userlib;
    return run(a);
  }

  if (strstr(name, "nspire-as")) {
    a[n++] = "arm-none-eabi-gcc" EXE; a[n++] = "-mcpu=arm926ej-s"; a[n++] = "-D"; a[n++] = "GNU_AS";
    for (int i = 1; i < argc; i++) a[n++] = argv[i];
    a[n++] = "-I"; a[n++] = join(sdk, "/include");
    return run(a);
  }

  mkdir(userinc, 0755);
  a[n++] = strstr(name, "g++") ? "arm-none-eabi-g++" EXE : "arm-none-eabi-gcc" EXE;
  a[n++] = "-mcpu=arm926ej-s"; a[n++] = "-D"; a[n++] = "_TINSPIRE"; a[n++] = "-fuse-ld=gold";
  for (int i = 1; i < argc; i++) a[n++] = argv[i];
  a[n++] = "-I"; a[n++] = userinc; a[n++] = "-I"; a[n++] = join(sdk, "/include"); a[n++] = "-I"; a[n++] = join(sdk, "/include/freetype2");
  return run(a);
}
