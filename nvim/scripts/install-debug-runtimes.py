#!/usr/bin/env python3
"""Install private debugger runtimes without changing system PHP or Java."""
import hashlib
import json
import os
import pathlib
import platform
import shutil
import subprocess
import tarfile
import tempfile
import zipfile

if platform.system() != "Linux" or platform.machine() != "x86_64":
    raise SystemExit("This runtime installer currently supports Linux x86_64.")
root = pathlib.Path(os.environ.get('XDG_DATA_HOME', pathlib.Path.home()/'.local/share')) / 'nvim/debug-tools'
root.mkdir(parents=True, exist_ok=True)
def download(url, path):
    print('Downloading', url, flush=True)
    subprocess.run(['curl', '-fLsS', '--retry', '3', url, '-o', str(path)], check=True)
with tempfile.TemporaryDirectory(prefix='nvim-debug-runtime-') as tmp:
    tmp = pathlib.Path(tmp)
    java = root/'jdk-21'
    if not (java/'bin/java').exists():
        url = 'https://api.github.com/repos/adoptium/temurin21-binaries/releases/latest'
        release = json.loads(subprocess.check_output(['curl', '-fLsS', url]))
        asset = next(a for a in release['assets'] if a['name'].startswith('OpenJDK21U-jdk_x64_linux_hotspot_') and a['name'].endswith('.tar.gz'))
        checksum_asset = next(a for a in release['assets'] if a['name'] == asset['name'] + '.sha256.txt')
        checksum = subprocess.check_output(['curl', '-fLsS', checksum_asset['browser_download_url']], text=True).split()[0]
        package = {'link': asset['browser_download_url'], 'checksum': checksum}
        archive = tmp/'jdk.tar.gz'
        download(package['link'], archive)
        assert hashlib.sha256(archive.read_bytes()).hexdigest() == package['checksum']
        dest = tmp/'jdk'
        dest.mkdir()
        with tarfile.open(archive) as f: f.extractall(dest, filter='data')
        shutil.move(str(next(dest.iterdir())), java)
        (root/'jdk-21-source.json').write_text(json.dumps(asset, indent=2)+'\n')
    subprocess.run([str(java/'bin/java'), '-version'], check=True)
    api = subprocess.check_output(['php', '-r', 'echo PHP_MAJOR_VERSION, ".", PHP_MINOR_VERSION, "-", PHP_ZTS, "-", PHP_DEBUG;'], text=True).strip()
    php = root/'php'/api
    php.mkdir(parents=True, exist_ok=True)
    extension = php/'xdebug.so'
    if not extension.exists():
        version = subprocess.check_output(['curl', '-fLsS', 'https://pecl.php.net/rest/r/xdebug/stable.txt'], text=True).strip()
        archive = tmp/'xdebug.tgz'
        download('https://xdebug.org/files/xdebug-'+version+'.tgz', archive)
        with tarfile.open(archive) as f: f.extractall(tmp, filter='data')
        source = tmp/('xdebug-'+version)
        for cmd in [['phpize'], ['./configure', '--enable-xdebug'], ['make', '-j4']]:
            subprocess.run(cmd, cwd=source, check=True)
        shutil.copy2(source/'modules/xdebug.so', extension)
        (php/'version.txt').write_text(version+'\n')
    subprocess.run(['php', '-d', 'zend_extension='+str(extension), '-r', 'echo "Xdebug ", phpversion("xdebug"), PHP_EOL;'], check=True)

    lua = root/'lua-debug'
    if not (lua/'bin/lua-debug').exists():
        metadata_url = 'https://open-vsx.org/api/actboy168/lua-debug/linux-x64/2.3.0'
        metadata = json.loads(subprocess.check_output(['curl', '-fLsS', '--compressed', metadata_url]))
        archive = tmp/'lua-debug.vsix'
        download(metadata['files']['download'], archive)
        checksum = subprocess.check_output(['curl', '-fLsS', metadata['files']['sha256']], text=True).split()[0]
        assert hashlib.sha256(archive.read_bytes()).hexdigest() == checksum
        dest = tmp/'lua-debug'
        with zipfile.ZipFile(archive) as f: f.extractall(dest)
        shutil.move(str(dest/'extension'), lua)
        for name in [lua/'bin/lua-debug', *lua.glob('runtime/linux-x64/*/lua')]:
            if name.exists(): name.chmod(0o755)
        (root/'lua-debug-source.json').write_text(json.dumps(metadata, indent=2)+'\n')
