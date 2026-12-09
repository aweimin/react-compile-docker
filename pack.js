#!/usr/bin/env node
/**
 * 将仓库中的构建脚本打包为 tar.gz / zip 归档(ESM 版,主脚本)。
 *
 * 用法:
 *   node pack.js                # 默认生成 .tar.gz
 *   node pack.js --zip          # 生成 .zip
 *   node pack.js --tar --zip    # 两种格式都生成
 *   node pack.js --out 自定义名  # 自定义输出文件名(不含扩展名)
 *
 * 文件清单优先来自 git ls-files(所有已跟踪文件);
 * 非 git 环境回退到内置清单(含 cleanup_cache.sh)。
 * 仅使用 Node 内置模块,无第三方依赖。
 * 注:.js 直接以 ESM 运行依赖 Node ≥ 22.7 的模块语法自动检测,
 *     旧版 Node 或 CommonJS 环境请使用备用脚本 pack.cjs。
 */
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { execFileSync } from 'node:child_process';

// ====== 参数解析 ======
const args = process.argv.slice(2);
let wantTar = false;
let wantZip = false;
let outBase = null;

const usage = () => console.log('用法: node pack.js [--tar] [--zip] [--out <名称>]');

for (let i = 0; i < args.length; i++) {
    const a = args[i];
    if (a === '--tar') wantTar = true;
    else if (a === '--zip') wantZip = true;
    else if (a === '--out') outBase = args[++i];
    else if (a === '--help' || a === '-h') { usage(); process.exit(0); }
    else { console.error(`未知参数: ${a}`); usage(); process.exit(1); }
}
if (!wantTar && !wantZip) wantTar = true;

// ====== 工具函数 ======
const logInfo = (msg) => console.log(`[INFO] ${msg}`);

// 文件清单:优先取 git 已跟踪文件,非 git 环境回退到固定清单
function listFiles() {
    const fallback = [
        'build_node.sh',
        'docker_build.sh',
        'docker_node_install.sh',
        'node_install.sh',
        'version.sh',
        'Dockerfile',
        'cleanup_cache.sh',
    ];
    try {
        const out = execFileSync('git', ['ls-files', '-z'], { encoding: 'buffer' });
        const files = out.toString().split('\0').filter(Boolean);
        // 目录不在 git 仓库但父目录是时,ls-files 会返回空而不报错,
        // 此时必须用回退清单,否则会打出空包。
        return files.length > 0 ? files : fallback;
    } catch {
        return fallback;
    }
}

// 归档内统一使用正斜杠路径,并加上顶层目录,解压不会散落当前目录
const entryName = (file, rootDir) => `${rootDir}/${file.split(path.sep).join('/')}`;

const dosTime = () => {
    const d = new Date();
    return ((d.getHours() << 11) | (d.getMinutes() << 5) | (d.getSeconds() >> 1)) & 0xffff;
};

const dosDate = () => {
    const d = new Date();
    return (((d.getFullYear() - 1980) << 9) | ((d.getMonth() + 1) << 5) | d.getDate()) & 0xffff;
};

// ====== ustar(tar)打包 ======
function tarHeader(entry, content, mtime) {
    if (entry.length > 100) throw new Error(`文件名过长: ${entry}`);
    const buf = Buffer.alloc(512);
    const write = (str, off, len) => buf.write(str, off, len, 'utf8');

    write(entry, 0, 100);                                                  // name
    write('0000644\0', 100, 8);                                            // mode
    write('0000000\0', 108, 8);                                            // uid
    write('0000000\0', 116, 8);                                            // gid
    write(content.length.toString(8).padStart(11, '0') + '\0', 124, 12);   // size
    write(Math.floor(mtime / 1000).toString(8).padStart(11, '0') + '\0', 136, 12); // mtime
    write('        ', 148, 8);                                             // chksum 占位
    write('0', 156, 1);                                                    // typeflag: 普通文件
    write('ustar\0', 257, 6);                                              // magic
    write('00', 263, 2);                                                   // version

    let sum = 0;
    for (const b of buf) sum += b;
    write(sum.toString(8).padStart(6, '0') + '\0 ', 148, 8);
    return buf;
}

function makeTar(files, rootDir) {
    const chunks = [];
    for (const file of files) {
        const content = fs.readFileSync(file);
        const mtime = fs.statSync(file).mtimeMs;
        chunks.push(tarHeader(entryName(file, rootDir), content, mtime));
        chunks.push(content);
        const pad = (512 - (content.length % 512)) % 512;
        if (pad) chunks.push(Buffer.alloc(pad));
    }
    chunks.push(Buffer.alloc(1024)); // 结束块
    return Buffer.concat(chunks);
}

// ====== zip 打包 ======
const CRC_TABLE = (() => {
    const t = new Uint32Array(256);
    for (let n = 0; n < 256; n++) {
        let c = n;
        for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
        t[n] = c >>> 0;
    }
    return t;
})();

function crc32(buf) {
    let c = 0xffffffff;
    for (let i = 0; i < buf.length; i++) c = CRC_TABLE[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
    return (c ^ 0xffffffff) >>> 0;
}

function makeZip(files, rootDir) {
    const localParts = [];
    const centralParts = [];
    let offset = 0;

    for (const file of files) {
        const nameBuf = Buffer.from(entryName(file, rootDir), 'utf8');
        const raw = fs.readFileSync(file);
        const compressed = zlib.deflateRawSync(raw, { level: 9 });
        const useDeflate = compressed.length < raw.length;
        const data = useDeflate ? compressed : raw;
        const crc = crc32(raw);

        const local = Buffer.alloc(30);
        local.writeUInt32LE(0x04034b50, 0);    // local file header 签名
        local.writeUInt16LE(20, 4);            // version needed
        local.writeUInt16LE(0x0800, 6);        // flags: UTF-8 文件名
        local.writeUInt16LE(useDeflate ? 8 : 0, 8); // method
        local.writeUInt16LE(dosTime(), 10);
        local.writeUInt16LE(dosDate(), 12);
        local.writeUInt32LE(crc, 14);
        local.writeUInt32LE(data.length, 18);  // 压缩后大小
        local.writeUInt32LE(raw.length, 20);   // 原始大小
        local.writeUInt16LE(nameBuf.length, 26);
        // extra 长度保持 0

        const central = Buffer.alloc(46);
        central.writeUInt32LE(0x02014b50, 0);  // central directory 签名
        central.writeUInt16LE(20, 4);          // version made by
        central.writeUInt16LE(20, 6);          // version needed
        central.writeUInt16LE(0x0800, 8);      // flags
        central.writeUInt16LE(useDeflate ? 8 : 0, 10); // method
        central.writeUInt16LE(dosTime(), 12);
        central.writeUInt16LE(dosDate(), 14);
        central.writeUInt32LE(crc, 16);
        central.writeUInt32LE(data.length, 20);
        central.writeUInt32LE(raw.length, 24);
        central.writeUInt16LE(nameBuf.length, 28);
        central.writeUInt32LE(offset, 42);     // local header 偏移

        localParts.push(local, nameBuf, data);
        centralParts.push(central, nameBuf);
        offset += local.length + nameBuf.length + data.length;
    }

    const centralBuf = Buffer.concat(centralParts);
    const eocd = Buffer.alloc(22);
    eocd.writeUInt32LE(0x06054b50, 0);         // EOCD 签名
    eocd.writeUInt16LE(files.length, 8);       // 本磁盘条目数
    eocd.writeUInt16LE(files.length, 10);      // 总条目数
    eocd.writeUInt32LE(centralBuf.length, 12);
    eocd.writeUInt32LE(offset, 16);            // central directory 偏移

    return Buffer.concat([...localParts, centralBuf, eocd]);
}

// ====== 主流程 ======
function main() {
    const stamp = new Date().toISOString().slice(0, 10).replace(/-/g, '');
    const base = (outBase || `react-compile-podman_${stamp}`).replace(/(\.tar\.gz|\.tgz|\.zip)$/, '');
    const rootDir = base;

    const files = listFiles().filter((f) => {
        try { return fs.statSync(f).isFile(); } catch { return false; }
    });
    if (files.length === 0) {
        console.error('[ERROR] 没有找到可打包的文件。');
        process.exit(1);
    }

    if (wantTar) {
        const out = `${base}.tar.gz`;
        fs.writeFileSync(out, zlib.gzipSync(makeTar(files, rootDir), { level: 9 }));
        logInfo(`已生成 ${out}(${files.length} 个文件)`);
    }
    if (wantZip) {
        const out = `${base}.zip`;
        fs.writeFileSync(out, makeZip(files, rootDir));
        logInfo(`已生成 ${out}(${files.length} 个文件)`);
    }
}

main();
