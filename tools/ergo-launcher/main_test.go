package main

import (
	"bytes"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// fakeOperator writes an executable that stands in for the operator binary.
func fakeOperator(t *testing.T, dir, name string) string {
	t.Helper()
	path := filepath.Join(dir, name)
	body := "#!/bin/sh\necho \"fake-operator $*\"\n"
	if err := os.WriteFile(path, []byte(body), 0o755); err != nil {
		t.Fatalf("write fake operator: %v", err)
	}
	return path
}

// fakeRepository writes an enrolled repository skeleton and returns its root.
func fakeRepository(t *testing.T) string {
	t.Helper()
	root := filepath.Join(t.TempDir(), "checkout")
	if err := os.MkdirAll(filepath.Join(root, ".purpose"), 0o755); err != nil {
		t.Fatalf("create repository: %v", err)
	}
	if err := os.WriteFile(filepath.Join(root, repositoryMarker), []byte("{}\n"), 0o644); err != nil {
		t.Fatalf("write repository marker: %v", err)
	}
	return root
}

func newHost(t *testing.T, wd string, env map[string]string) (*host, *bytes.Buffer, *[]string) {
	t.Helper()
	var out bytes.Buffer
	calls := &[]string{}
	h := &host{
		getenv: func(name string) string {
			if value, ok := env[name]; ok {
				return value
			}
			return os.Getenv(name)
		},
		wd:     wd,
		self:   filepath.Join(t.TempDir(), "ergo-launcher"),
		stdout: &out,
		stderr: &out,
		exec: func(name string, args ...string) (string, error) {
			*calls = append(*calls, name+" "+strings.Join(args, " "))
			return "", nil
		},
	}
	return h, &out, calls
}

func TestRefusesOutsideAnEnrolledRepository(t *testing.T) {
	t.Setenv("XDG_CACHE_HOME", t.TempDir())
	outside := t.TempDir()
	h, out, calls := newHost(t, outside, map[string]string{})

	if code := h.run([]string{"vcs", "status"}); code != 2 {
		t.Fatalf("exit code = %d, want 2 (output: %s)", code, out.String())
	}
	if !strings.Contains(out.String(), "no enrolled repository") {
		t.Fatalf("refusal is not explicit: %s", out.String())
	}
	if len(*calls) != 0 {
		t.Fatalf("a Nix client was started outside a repository: %v", *calls)
	}
}

func TestExportedOperatorRunsWithoutNix(t *testing.T) {
	t.Setenv("XDG_CACHE_HOME", t.TempDir())
	root := fakeRepository(t)
	operator := fakeOperator(t, t.TempDir(), "ergo")

	h, out, calls := newHost(t, root, map[string]string{"REPOSITORY_OPERATOR_BIN": operator})

	if code := h.run([]string{"vcs", "status"}); code != 0 {
		t.Fatalf("exit code = %d, want 0 (output: %s)", code, out.String())
	}
	if !strings.Contains(out.String(), "fake-operator vcs status") {
		t.Fatalf("the exported operator did not run: %s", out.String())
	}
	if len(*calls) != 0 {
		t.Fatalf("a Nix client was started: %v", *calls)
	}
}

func TestLegacyExportAloneIsIgnored(t *testing.T) {
	t.Setenv("XDG_CACHE_HOME", t.TempDir())
	t.Setenv("REPOSITORY_OPERATOR_BIN", "")
	root := fakeRepository(t)
	operator := fakeOperator(t, t.TempDir(), "ergo")

	h, _, calls := newHost(t, root, map[string]string{"REPOSITORY_MANAGER_BIN": operator})
	if bin, source, err := h.resolve(root, false); err == nil {
		t.Fatalf("legacy export unexpectedly selected %q from %q", bin, source)
	}
	if len(*calls) != 0 {
		t.Fatalf("a Nix client was started: %v", *calls)
	}
}

func TestHostWideExportOfTheLauncherItselfIsIgnored(t *testing.T) {
	t.Setenv("XDG_CACHE_HOME", t.TempDir())
	root := fakeRepository(t)
	h, out, calls := newHost(t, root, map[string]string{})
	// The host-wide export points at the launcher itself: it is not an
	// operator, and exec'ing it would loop forever.
	self := filepath.Join(t.TempDir(), "ergo")
	if err := os.WriteFile(self, []byte("#!/bin/sh\necho LAUNCHER-SELF\n"), 0o755); err != nil {
		t.Fatalf("write launcher stand-in: %v", err)
	}
	h.self = self
	h.getenv = func(name string) string {
		if name == "REPOSITORY_OPERATOR_BIN" {
			return self
		}
		return ""
	}
	// No operator output is available, so the build fallback must fail.
	h.exec = func(name string, args ...string) (string, error) {
		*calls = append(*calls, name+" "+strings.Join(args, " "))
		return "", os.ErrNotExist
	}

	if code := h.run([]string{"vcs", "status"}); code != 2 {
		t.Fatalf("exit code = %d, want 2 (output: %s)", code, out.String())
	}
	if strings.Contains(out.String(), "LAUNCHER-SELF") {
		t.Fatalf("the launcher exec'd itself: %s", out.String())
	}
}

func TestHelpNeverStartsANixClient(t *testing.T) {
	t.Setenv("XDG_CACHE_HOME", t.TempDir())
	root := fakeRepository(t)

	for _, arg := range []string{"--help", "-h", "help"} {
		h, out, calls := newHost(t, root, map[string]string{})

		if code := h.run([]string{arg}); code != 0 {
			t.Fatalf("%s: exit code = %d, want 0 (output: %s)", arg, code, out.String())
		}
		if !strings.Contains(out.String(), "host entry point") {
			t.Fatalf("%s did not print the launcher usage: %s", arg, out.String())
		}
		if len(*calls) != 0 {
			t.Fatalf("%s started a Nix client: %v", arg, *calls)
		}
	}
}

// fakePackage writes a package directory with an operator in its bin and
// returns the package and the binary.
func fakePackage(t *testing.T) (string, string) {
	t.Helper()
	store := t.TempDir()
	if err := os.MkdirAll(filepath.Join(store, "bin"), 0o755); err != nil {
		t.Fatalf("create store path: %v", err)
	}
	return store, fakeOperator(t, filepath.Join(store, "bin"), "ergo")
}

// linkOut does what `nix build --out-link` does for the fake Nix client.
func linkOut(t *testing.T, args []string, store string) {
	t.Helper()
	for i, arg := range args {
		if arg == "--out-link" {
			os.Remove(args[i+1])
			if err := os.Symlink(store, args[i+1]); err != nil {
				t.Fatalf("create out-link: %v", err)
			}
		}
	}
}

// writeCacheEntry records bin as root's cached operator.
func writeCacheEntry(t *testing.T, cache, root, bin string) {
	t.Helper()
	entry := filepath.Join(cache, "ergo-launcher", cacheKey(root))
	if err := os.MkdirAll(filepath.Dir(entry), 0o755); err != nil {
		t.Fatalf("create cache directory: %v", err)
	}
	if err := os.WriteFile(entry, []byte(bin+"\n"), 0o644); err != nil {
		t.Fatalf("write cache entry: %v", err)
	}
}

func TestCachedOperatorIsReusedWithoutNix(t *testing.T) {
	cache := t.TempDir()
	t.Setenv("XDG_CACHE_HOME", cache)
	root := fakeRepository(t)
	store, operator := fakePackage(t)

	h, out, calls := newHost(t, root, map[string]string{})
	writeCacheEntry(t, cache, root, operator)
	linkOut(t, []string{"--out-link", filepath.Join(cache, "ergo-launcher", gcRootName(root))}, store)

	if code := h.run([]string{"vcs", "status"}); code != 0 {
		t.Fatalf("exit code = %d, want 0 (output: %s)", code, out.String())
	}
	if !strings.Contains(out.String(), "fake-operator vcs status") {
		t.Fatalf("the cached operator did not run: %s", out.String())
	}
	if len(*calls) != 0 {
		t.Fatalf("a Nix client was started: %v", *calls)
	}
}

func TestAnUnrootedCacheEntryIsRebuiltOnce(t *testing.T) {
	cache := t.TempDir()
	t.Setenv("XDG_CACHE_HOME", cache)
	root := fakeRepository(t)
	store, operator := fakePackage(t)
	// What an earlier launcher left behind: an entry and no out-link.
	writeCacheEntry(t, cache, root, operator)

	for run, want := range []int{1, 0} {
		h, out, calls := newHost(t, root, map[string]string{})
		h.exec = func(name string, args ...string) (string, error) {
			*calls = append(*calls, name+" "+strings.Join(args, " "))
			linkOut(t, args, store)
			return store, nil
		}
		if code := h.run([]string{"vcs", "status"}); code != 0 {
			t.Fatalf("run %d: exit code = %d, want 0 (output: %s)", run, code, out.String())
		}
		if len(*calls) != want {
			t.Fatalf("run %d: Nix clients started = %d, want %d: %v", run, len(*calls), want, *calls)
		}
	}
}

func TestTheRepositorysOwnLauncherIsUsedWhenItShipsOne(t *testing.T) {
	t.Setenv("XDG_CACHE_HOME", t.TempDir())
	root := fakeRepository(t)
	if err := os.MkdirAll(filepath.Join(root, "bin"), 0o755); err != nil {
		t.Fatalf("create bin directory: %v", err)
	}
	fakeOperator(t, filepath.Join(root, "bin"), "repo")

	h, out, calls := newHost(t, root, map[string]string{})
	h.exec = func(name string, args ...string) (string, error) {
		*calls = append(*calls, name+" "+strings.Join(args, " "))
		return "", fmt.Errorf("error: flake does not provide attribute 'packages.x86_64-linux.ergo'")
	}

	// The operator is tried first: the checkout's own launcher is the last
	// resort, never a stand-in in front of the operator.
	if code := h.run([]string{"vcs", "status"}); code != 0 {
		t.Fatalf("exit code = %d, want 0 (output: %s)", code, out.String())
	}
	if !strings.Contains(out.String(), "fake-operator vcs status") {
		t.Fatalf("the repository launcher did not run: %s", out.String())
	}
	if len(*calls) == 0 {
		t.Fatal("the operator was never tried")
	}

	// The second call must not repeat the realization attempt: the checkout
	// is remembered as publishing no operator output.
	second, out2, calls2 := newHost(t, root, map[string]string{})
	second.exec = func(name string, args ...string) (string, error) {
		*calls2 = append(*calls2, name+" "+strings.Join(args, " "))
		return "", fmt.Errorf("error: flake does not provide attribute")
	}
	if code := second.run([]string{"vcs", "status"}); code != 0 {
		t.Fatalf("exit code = %d, want 0 (output: %s)", code, out2.String())
	}
	if len(*calls2) != 0 {
		t.Fatalf("the realization was repeated: %v", *calls2)
	}
}

func TestACachedPathThatNamesTheLauncherIsRefused(t *testing.T) {
	cache := t.TempDir()
	t.Setenv("XDG_CACHE_HOME", cache)
	root := fakeRepository(t)

	h, out, calls := newHost(t, root, map[string]string{})
	// A cache entry naming the launcher itself would exec it forever.
	entry := filepath.Join(cache, "ergo-launcher", cacheKey(root))
	if err := os.MkdirAll(filepath.Dir(entry), 0o755); err != nil {
		t.Fatalf("create cache directory: %v", err)
	}
	if err := os.WriteFile(entry, []byte(h.self+"\n"), 0o644); err != nil {
		t.Fatalf("write cache entry: %v", err)
	}
	h.exec = func(name string, args ...string) (string, error) {
		*calls = append(*calls, name+" "+strings.Join(args, " "))
		return "", os.ErrNotExist
	}

	if code := h.run([]string{"vcs", "status"}); code != 2 {
		t.Fatalf("exit code = %d, want 2 (output: %s)", code, out.String())
	}
	if len(*calls) != 2 {
		t.Fatalf("the cached launcher was not refused: %v", *calls)
	}
}

func TestTheCacheKeyMovesWithTheOperatorSource(t *testing.T) {
	root := fakeRepository(t)
	src := filepath.Join(root, "tools", "repository-operator", "src")
	if err := os.MkdirAll(src, 0o755); err != nil {
		t.Fatalf("create operator source: %v", err)
	}
	source := filepath.Join(src, "main.rs")
	if err := os.WriteFile(source, []byte("fn main() {}\n"), 0o644); err != nil {
		t.Fatalf("write operator source: %v", err)
	}
	before := cacheKey(root)
	if err := os.WriteFile(source, []byte("fn main() { /* edited */ }\n"), 0o644); err != nil {
		t.Fatalf("edit operator source: %v", err)
	}
	if err := os.Chtimes(source, time.Now().Add(time.Minute), time.Now().Add(time.Minute)); err != nil {
		t.Fatalf("touch operator source: %v", err)
	}
	if after := cacheKey(root); after == before {
		t.Fatal("the cache key did not move with the operator source")
	}
}

func TestVersionNeverStartsANixClient(t *testing.T) {
	t.Setenv("XDG_CACHE_HOME", t.TempDir())
	root := fakeRepository(t)

	for _, arg := range []string{"--version", "-V"} {
		h, out, calls := newHost(t, root, map[string]string{})
		if code := h.run([]string{arg}); code != 0 {
			t.Fatalf("%s: exit code = %d, want 0 (output: %s)", arg, code, out.String())
		}
		if !strings.Contains(out.String(), "host launcher") {
			t.Fatalf("%s did not print the launcher version: %s", arg, out.String())
		}
		if len(*calls) != 0 {
			t.Fatalf("%s started a Nix client: %v", arg, *calls)
		}
	}
}

func TestOneBuildIsCachedAndReused(t *testing.T) {
	cache := t.TempDir()
	t.Setenv("XDG_CACHE_HOME", cache)
	root := fakeRepository(t)
	store := t.TempDir()
	if err := os.MkdirAll(filepath.Join(store, "bin"), 0o755); err != nil {
		t.Fatalf("create store path: %v", err)
	}
	fakeOperator(t, filepath.Join(store, "bin"), "ergo")

	h, out, calls := newHost(t, root, map[string]string{})
	h.exec = func(name string, args ...string) (string, error) {
		*calls = append(*calls, name+" "+strings.Join(args, " "))
		linkOut(t, args, store)
		return store, nil
	}

	if code := h.run([]string{"vcs", "status"}); code != 0 {
		t.Fatalf("exit code = %d, want 0 (output: %s)", code, out.String())
	}
	if len(*calls) != 1 {
		t.Fatalf("Nix clients started = %d, want 1: %v", len(*calls), *calls)
	}
	if !strings.Contains((*calls)[0], "path:"+root+"#ergo") {
		t.Fatalf("unexpected installable: %s", (*calls)[0])
	}

	// The second call must come from the cache, with no Nix client.
	second, out2, calls2 := newHost(t, root, map[string]string{})
	if code := second.run([]string{"vcs", "status"}); code != 0 {
		t.Fatalf("exit code = %d, want 0 (output: %s)", code, out2.String())
	}
	if len(*calls2) != 0 {
		t.Fatalf("the cached operator was not reused: %v", *calls2)
	}
}

func TestTheBuildAsksForTwoAttributesAtMost(t *testing.T) {
	t.Setenv("XDG_CACHE_HOME", t.TempDir())
	root := fakeRepository(t)

	h, out, calls := newHost(t, root, map[string]string{})
	h.exec = func(name string, args ...string) (string, error) {
		*calls = append(*calls, name+" "+strings.Join(args, " "))
		return "", os.ErrNotExist
	}

	if code := h.run([]string{"vcs", "status"}); code != 2 {
		t.Fatalf("exit code = %d, want 2 (output: %s)", code, out.String())
	}
	if len(*calls) != 2 {
		t.Fatalf("Nix clients started = %d, want 2 (ergo, repo): %v", len(*calls), *calls)
	}
}

func TestTheCacheKeyMovesWithTheLock(t *testing.T) {
	root := fakeRepository(t)
	before := cacheKey(root)
	if err := os.WriteFile(filepath.Join(root, "flake.lock"), []byte("{\"a\":1}\n"), 0o644); err != nil {
		t.Fatalf("write flake.lock: %v", err)
	}
	if after := cacheKey(root); after == before {
		t.Fatal("the cache key did not move with flake.lock")
	}
}

func TestOneRepositoryHasOneCacheKey(t *testing.T) {
	root := fakeRepository(t)
	link := filepath.Join(t.TempDir(), "checkout-link")
	if err := os.Symlink(root, link); err != nil {
		t.Fatalf("symlink repository: %v", err)
	}
	if cacheKey(root) != cacheKey(link) {
		t.Fatal("two paths to the same repository produced two cache keys")
	}
}

func TestTheBuildLeavesNixAGcRoot(t *testing.T) {
	cache := t.TempDir()
	t.Setenv("XDG_CACHE_HOME", cache)
	root := fakeRepository(t)

	h, _, calls := newHost(t, root, map[string]string{})
	h.run([]string{"vcs", "status"})

	want := "--out-link " + filepath.Join(cache, "ergo-launcher", gcRootName(root))
	if len(*calls) == 0 || !strings.Contains((*calls)[0], want) || strings.Contains((*calls)[0], "--no-link") {
		t.Fatalf("the build registers no GC root (want %q): %v", want, *calls)
	}
}

// withSourceFilter gives a repository a source filter script.
func withSourceFilter(t *testing.T, root string) string {
	t.Helper()
	script := filepath.Join(root, filepath.FromSlash(sourceFilterScript))
	if err := os.MkdirAll(filepath.Dir(script), 0o755); err != nil {
		t.Fatalf("create script directory: %v", err)
	}
	if err := os.WriteFile(script, []byte("#!/usr/bin/env bash\n"), 0o755); err != nil {
		t.Fatalf("write source filter: %v", err)
	}
	return script
}

func TestTheCheckoutsSourceFilterNamesWhatIsBuilt(t *testing.T) {
	t.Setenv("XDG_CACHE_HOME", t.TempDir())
	root := physicalRoot(fakeRepository(t))
	script := withSourceFilter(t, root)
	store := t.TempDir()
	if err := os.MkdirAll(filepath.Join(store, "bin"), 0o755); err != nil {
		t.Fatalf("create store path: %v", err)
	}
	fakeOperator(t, filepath.Join(store, "bin"), "ergo")

	h, out, calls := newHost(t, root, map[string]string{})
	h.exec = func(name string, args ...string) (string, error) {
		*calls = append(*calls, name+" "+strings.Join(args, " "))
		if name == "bash" {
			return "path:/nix/store/filtered-source\n", nil
		}
		return store, nil
	}

	if code := h.run([]string{"vcs", "status"}); code != 0 {
		t.Fatalf("exit code = %d, want 0 (output: %s)", code, out.String())
	}
	if len(*calls) != 2 || (*calls)[0] != "bash "+script+" "+root {
		t.Fatalf("the filter was not run first: %v", *calls)
	}
	if !strings.Contains((*calls)[1], "path:/nix/store/filtered-source#ergo") || strings.Contains((*calls)[1], "path:"+root+"#") {
		t.Fatalf("the build did not use the filtered source: %s", (*calls)[1])
	}
}

func TestAFailingSourceFilterStartsNoBuild(t *testing.T) {
	cases := []struct {
		name, out string
		err       error
	}{
		{name: "error", err: os.ErrDeadlineExceeded},
		{name: "empty output"},
		{name: "extra output", out: "warning: noise\npath:/nix/store/x\n"},
		{name: "tab separated", out: "path:/nix/store/x\tpath:/nix/store/y\n"},
	}
	for _, tc := range cases {
		t.Setenv("XDG_CACHE_HOME", t.TempDir())
		root := fakeRepository(t)
		withSourceFilter(t, root)
		h, out, calls := newHost(t, root, map[string]string{})
		h.exec = func(name string, args ...string) (string, error) {
			*calls = append(*calls, name+" "+strings.Join(args, " "))
			return tc.out, tc.err
		}

		if code := h.run([]string{"vcs", "status"}); code != 2 {
			t.Fatalf("%s: exit code = %d, want 2 (output: %s)", tc.name, code, out.String())
		}
		if len(*calls) != 1 || !strings.HasPrefix((*calls)[0], "bash ") {
			t.Fatalf("%s: a build started without a filtered source: %v", tc.name, *calls)
		}
	}
}

func TestABrokenSourceFilterNeverFallsBackToTheWholeCheckout(t *testing.T) {
	broken := map[string]func(script string) error{
		"dangling link": func(script string) error { return os.Symlink(script+".missing", script) },
		"directory":     func(script string) error { return os.Mkdir(script, 0o755) },
		"link loop":     func(script string) error { return os.Symlink(script, script) },
	}
	for name, breakIt := range broken {
		t.Setenv("XDG_CACHE_HOME", t.TempDir())
		root := fakeRepository(t)
		script := withSourceFilter(t, root)
		if err := os.Remove(script); err != nil {
			t.Fatalf("%s: remove filter: %v", name, err)
		}
		if err := breakIt(script); err != nil {
			t.Fatalf("%s: break filter: %v", name, err)
		}
		h, out, calls := newHost(t, root, map[string]string{})

		if code := h.run([]string{"vcs", "status"}); code != 2 {
			t.Fatalf("%s: exit code = %d, want 2 (output: %s)", name, code, out.String())
		}
		if len(*calls) != 0 {
			t.Fatalf("%s: a command ran for a broken filter: %v", name, *calls)
		}
	}
}

func TestTheLauncherRefusesToRunInsideItsOwnRealization(t *testing.T) {
	t.Setenv("XDG_CACHE_HOME", t.TempDir())
	root := fakeRepository(t)
	h, out, calls := newHost(t, root, map[string]string{realizingEnv: "1"})

	for _, args := range [][]string{{"vcs", "status"}, {"--help"}, {}} {
		if code := h.run(args); code != 2 {
			t.Fatalf("%v: exit code = %d, want 2 (output: %s)", args, code, out.String())
		}
	}
	if len(*calls) != 0 {
		t.Fatalf("a command started inside a realization: %v", *calls)
	}
	if !strings.Contains(out.String(), "already realizing") {
		t.Fatalf("the refusal does not say why: %s", out.String())
	}
}

func TestRealizationCommandsMarkThemselves(t *testing.T) {
	out, err := execCommand("sh", "-c", `printf %s "$ERGO_LAUNCHER_REALIZING"`)
	if err != nil || out != "1" {
		t.Fatalf("ERGO_LAUNCHER_REALIZING = %q, err %v", out, err)
	}
}

func TestAnUnwritableCacheDirectoryLinksNothing(t *testing.T) {
	if os.Geteuid() == 0 {
		t.Skip("root can write to any directory")
	}
	cache := t.TempDir()
	dir := filepath.Join(cache, "ergo-launcher")
	if err := os.MkdirAll(dir, 0o555); err != nil {
		t.Fatalf("create cache directory: %v", err)
	}
	t.Cleanup(func() { os.Chmod(dir, 0o755) })
	t.Setenv("XDG_CACHE_HOME", cache)
	root := fakeRepository(t)

	h, _, calls := newHost(t, root, map[string]string{})
	h.run([]string{"vcs", "status"})

	if len(*calls) == 0 || !strings.Contains((*calls)[0], "--no-link") || strings.Contains((*calls)[0], "--out-link") {
		t.Fatalf("a build in an unwritable cache directory must not ask for a link: %v", *calls)
	}
}

func TestRealizationCommandsDoNotLoadDirenv(t *testing.T) {
	out, err := execCommand("sh", "-c", `printf %s "$DIRENV_DISABLE"`)
	if err != nil || out != "1" {
		t.Fatalf("DIRENV_DISABLE = %q, err %v", out, err)
	}
}
