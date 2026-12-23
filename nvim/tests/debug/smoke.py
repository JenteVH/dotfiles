#!/usr/bin/env python3
"""Run real nvim-dap sessions against isolated temporary fixtures."""
import concurrent.futures
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

suite = Path(__file__).resolve().parent
config = suite.parents[1]
cases = sys.argv[1:] or [
    'c', 'cpp', 'rust', 'rust_test', 'python', 'python_test', 'go', 'go_test',
    'javascript', 'typescript', 'php', 'bash', 'lua', 'lua54', 'lua51', 'luajit',
    'nlua', 'java_discovery',
]
root = Path(tempfile.mkdtemp(prefix='nvim-debug-smoke-'))
fixtures = root/'fixtures'
shutil.copytree(suite/'fixtures', fixtures)
(fixtures/'java/.git').mkdir()  # Bound jdtls to this fixture, even inside a Git checkout.

def build(command):
    subprocess.run([str(x) for x in command], check=True)

if 'c' in cases:
    build(['cc', '-g', '-O0', fixtures/'main.c', '-o', fixtures/'c-example'])
if 'cpp' in cases:
    build(['c++', '-g', '-O0', fixtures/'main.cpp', '-o', fixtures/'cpp-example'])
if 'java' in cases or 'java_discovery' in cases:
    (fixtures/'java/bin').mkdir()
    build(['javac', '-g', '-d', fixtures/'java/bin', fixtures/'java/src/Main.java'])
if 'typescript' in cases:
    tsc = shutil.which('tsc')
    bundled = Path('/usr/lib/node_modules/@vtsls/language-server/node_modules/typescript/bin/tsc')
    if not tsc and not bundled.exists():
        raise SystemExit('TypeScript test needs tsc (or the installed vtsls TypeScript compiler).')
    command = [tsc] if tsc else ['node', str(bundled)]
    build(command + ['--sourceMap', '--target', 'es2022', '--outDir', str(fixtures/'typescript/dist'), str(fixtures/'typescript/main.ts')])

def run(case):
    env = dict(os.environ, DEBUG_CASE=case, DEBUG_FIXTURES=str(fixtures),
               DEBUG_CONFIG=str(config), DEBUG_SESSION=str(suite/"session.lua"), DEBUG_TEST_ROOT=str(root), DEBUG_TEST_INIT=str(suite/'init.lua'),
               XDG_CACHE_HOME=str(root/('cache-'+case)), XDG_STATE_HOME=str(root/('state-'+case)),
               NVIM_LOG_FILE=str(root/(case+'-nvim.log')), DEBUGINFOD_URLS='')
    try:
        result = subprocess.run(['nvim', '--headless', '-u', str(suite/'init.lua'), '-i', 'NONE',
                                 '-c', "lua local ok,err=pcall(dofile,vim.env.DEBUG_SESSION); if not ok then print(err); vim.cmd('cquit') end"],
                                env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, timeout=150, cwd=root)
        (root/(case+'.log')).write_text(result.stdout)
        passed = result.returncode == 0 and 'PASS '+case+':' in result.stdout
        print(('PASS ' if passed else 'FAIL ')+case, flush=True)
        if not passed:
            print(result.stdout[-1500:], flush=True)
        return passed
    except subprocess.TimeoutExpired as error:
        print('FAIL '+case+': Neovim timed out', flush=True)
        output=error.stdout or b''
        if isinstance(output,bytes): output=output.decode(errors='replace')
        (root/(case+'.log')).write_text(output)
        print(output[-1500:],flush=True)
        return False

with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
    passed = list(pool.map(run, cases))
print('Logs and temporary fixtures:', root)
sys.exit(0 if all(passed) else 1)
