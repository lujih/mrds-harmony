import { socket } from '@kit.NetworkKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';

/**
 * 本机回环媒体服务器：把离线下载目录中的 HLS 播放列表和分片通过 127.0.0.1 提供给 AVPlayer。
 *
 * 系统缓存的 m3u8 仍指向远端分片；AVPlayer 的 HLS 栈只接受网络/文件描述符源，
 * 直接喂 file:// 分片会以 IO 错误失败。这里启动一个最小 HTTP/1.1 服务，
 * 把分片按其下载顺序映射到本地文件，播放器即可像在线播放一样工作，且完全不出网。
 */
export class LocalMediaServer {
  private server: socket.TCPSocketServer | null = null;
  private port: number = 0;
  private playlistText: string = '';
  private dir: string = '';
  private prefix: string = '';
  private segmentCount: number = 0;
  private keyPath: string = '';
  private buffers: Map<number, string> = new Map<number, string>();
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  /** 同时处理的响应上限：播放器会并行预取大量分片，不限流会瞬时堆出 GB 级内存。 */
  private activeResponses: number = 0;
  private waiting: (() => void)[] = [];
  private servedSegments: number = 0;

  /** 启动服务并返回可直接交给 AVPlayer 的播放地址；失败抛错。 */
  async start(playlistPath: string): Promise<string> {
    const slash: number = playlistPath.lastIndexOf('/');
    this.dir = slash > 0 ? playlistPath.substring(0, slash) : playlistPath;
    const name: string = slash >= 0 ? playlistPath.substring(slash + 1) : playlistPath;
    const dot: number = name.lastIndexOf('.');
    this.prefix = dot > 0 ? name.substring(0, dot) : name;
    const raw: string = fs.readTextSync(playlistPath);
    this.keyPath = this.dir + '/crypt.key';

    const server: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
    this.server = server;
    server.on('connect', (conn: socket.TCPSocketConnection): void => {
      this.bindConnection(conn);
    });
    await server.listen({ address: '127.0.0.1', port: 0, family: 1 });
    const addr: socket.NetAddress = await server.getLocalAddress();
    this.port = addr.port ?? 0;
    if (this.port <= 0) {
      throw new Error('local server port unavailable');
    }
    this.playlistText = this.rewrite(raw);
    let local: number = 0;
    for (let i = 0; i < this.segmentCount; i++) {
      if (this.exists(this.dir + '/' + this.prefix + i.toString() + '.ts')) {
        local++;
      }
    }
    console.info('[LMS] start segments=' + this.segmentCount.toString() +
      ' local=' + local.toString() +
      ' key=' + this.fileSize(this.keyPath).toString() +
      ' endlist=' + (raw.indexOf('#EXT-X-ENDLIST') >= 0 ? 'yes' : 'no') +
      ' port=' + this.port.toString());
    return 'http://127.0.0.1:' + this.port.toString() + '/index.m3u8';
  }

  async stop(): Promise<void> {
    console.info('[LMS] stop served=' + this.servedSegments.toString());
    const server: socket.TCPSocketServer | null = this.server;
    this.server = null;
    this.buffers.clear();
    this.activeResponses = 0;
    const pending: (() => void)[] = this.waiting;
    this.waiting = [];
    for (let i = 0; i < pending.length; i++) {
      pending[i]();
    }
    if (server !== null) {
      try {
        await server.close();
      } catch (e) {
      }
    }
  }

  /** 把远端分片按出现顺序替换成本机路径；密钥已缓存时也指向本机。 */
  private rewrite(raw: string): string {
    const lines: string[] = raw.split('\n');
    let out: string = '';
    let index: number = 0;
    for (let i = 0; i < lines.length; i++) {
      let line: string = lines[i].trim();
      if (line.length === 0) {
        continue;
      }
      if (line.startsWith('#EXT-X-KEY')) {
        if (this.fileSize(this.keyPath) > 0) {
          line = this.replaceUri(line, this.base() + '/key');
        }
        out += line + '\n';
        continue;
      }
      if (line.startsWith('#')) {
        out += line + '\n';
        continue;
      }
      const local: string = this.dir + '/' + this.prefix + index.toString() + '.ts';
      out += (this.exists(local) ? this.base() + '/seg/' + index.toString() : line) + '\n';
      index++;
    }
    this.segmentCount = index;
    return out;
  }

  private replaceUri(line: string, uri: string): string {
    const at: number = line.indexOf('URI="');
    if (at < 0) {
      return line;
    }
    const end: number = line.indexOf('"', at + 5);
    if (end < 0) {
      return line;
    }
    return line.substring(0, at + 5) + uri + line.substring(end);
  }

  private base(): string {
    return 'http://127.0.0.1:' + this.port.toString();
  }

  private exists(path: string): boolean {
    try {
      return fs.accessSync(path);
    } catch (e) {
      return false;
    }
  }

  private bindConnection(conn: socket.TCPSocketConnection): void {
    conn.on('message', (info: socket.SocketMessageInfo): void => {
      const prev: string = this.buffers.get(conn.clientId) ?? '';
      const text: string = prev + this.decoder.decodeToString(new Uint8Array(info.message));
      const end: number = text.indexOf('\r\n\r\n');
      if (end < 0) {
        this.buffers.set(conn.clientId, text);
        return;
      }
      this.buffers.delete(conn.clientId);
      this.respond(conn, text.substring(0, end)).catch((): void => {
      });
    });
    conn.on('error', (): void => {
      this.buffers.delete(conn.clientId);
    });
  }

  private async respond(conn: socket.TCPSocketConnection, head: string): Promise<void> {
    try {
      const lines: string[] = head.split('\r\n');
      const first: string[] = lines.length > 0 ? lines[0].split(' ') : [];
      const path: string = first.length > 1 ? first[1] : '/';
      let rangeStart: number = -1;
      let rangeEnd: number = -1;
      for (let i = 1; i < lines.length; i++) {
        if (lines[i].toLowerCase().startsWith('range:')) {
          const value: string = lines[i].substring(6).trim();
          const eq: number = value.indexOf('=');
          const dash: number = value.indexOf('-', eq + 1);
          if (eq >= 0 && dash > eq) {
            rangeStart = Number.parseInt(value.substring(eq + 1, dash), 10);
            const tail: string = value.substring(dash + 1);
            rangeEnd = tail.length > 0 ? Number.parseInt(tail, 10) : -1;
          }
        }
      }

      if (path.startsWith('/seg/')) {
        const index: number = Number.parseInt(path.substring(5), 10);
        if (Number.isFinite(index) && index >= 0 && index < this.segmentCount) {
          const filePath: string = this.dir + '/' + this.prefix + index.toString() + '.ts';
          const size: number = this.fileSize(filePath);
          if (size > 0) {
            if (index < 3) {
              console.info('[LMS] seg ' + index.toString() + ' size=' + size.toString());
            }
            this.servedSegments++;
            let start: number = 0;
            let end: number = size - 1;
            let partial: boolean = false;
            if (rangeStart >= 0 && rangeStart < size) {
              start = rangeStart;
              end = rangeEnd >= 0 && rangeEnd < size ? rangeEnd : size - 1;
              partial = true;
            }
            const length: number = end - start + 1;
            const header: string = (partial ? 'HTTP/1.1 206 Partial Content\r\n' : 'HTTP/1.1 200 OK\r\n') +
              'Content-Type: video/mp2t\r\n' +
              'Content-Length: ' + length.toString() + '\r\n' +
              'Accept-Ranges: bytes\r\n' +
              (partial ? 'Content-Range: bytes ' + start.toString() + '-' + end.toString() + '/' + size.toString() + '\r\n' : '') +
              'Connection: close\r\n\r\n';
            await this.acquire();
            try {
              await this.sendFile(conn, header, filePath, start, length);
            } finally {
              this.release();
            }
            await this.sleep(20);
            await conn.close();
            return;
          }
        }
        console.info('[LMS] miss ' + path);
        await conn.send({ data: 'HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n' });
        await conn.close();
        return;
      }

      let body: ArrayBuffer | null = null;
      let mime: string = 'application/octet-stream';
      if (path === '/index.m3u8') {
        const encoded: Uint8Array = new util.TextEncoder().encodeInto(this.playlistText);
        body = encoded.buffer.slice(encoded.byteOffset, encoded.byteOffset + encoded.byteLength);
        mime = 'application/vnd.apple.mpegurl';
      } else if (path === '/key') {
        body = this.readFile(this.keyPath);
        if (body !== null) {
          console.info('[LMS] key served bytes=' + body.byteLength.toString());
        }
      }

      if (body === null) {
        console.info('[LMS] miss ' + path);
        await conn.send({ data: 'HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n' });
        await conn.close();
        return;
      }

      let total: number = body.byteLength;
      let start: number = 0;
      let end: number = total - 1;
      let partial: boolean = false;
      if (rangeStart >= 0 && rangeStart < total) {
        start = rangeStart;
        end = rangeEnd >= 0 && rangeEnd < total ? rangeEnd : total - 1;
        partial = true;
      }
      const length: number = end - start + 1;
      const header: string = (partial ? 'HTTP/1.1 206 Partial Content\r\n' : 'HTTP/1.1 200 OK\r\n') +
        'Content-Type: ' + mime + '\r\n' +
        'Content-Length: ' + length.toString() + '\r\n' +
        'Accept-Ranges: bytes\r\n' +
        (partial ? 'Content-Range: bytes ' + start.toString() + '-' + end.toString() + '/' + total.toString() + '\r\n' : '') +
        'Connection: close\r\n\r\n';
      const slice: ArrayBuffer = start === 0 && length === total ? body : body.slice(start, end + 1);
      await this.sendAll(conn, header, slice);
      await this.sleep(80);
      await conn.close();
    } catch (e) {
      try {
        await conn.close();
      } catch (ignored) {
      }
    }
  }

  private async acquire(): Promise<void> {
    if (this.activeResponses < 4) {
      this.activeResponses++;
      return;
    }
    await new Promise<void>((resolve: () => void): void => {
      this.waiting.push(resolve);
    });
    this.activeResponses++;
  }

  private release(): void {
    if (this.activeResponses > 0) {
      this.activeResponses--;
    }
    const next: (() => void) | undefined = this.waiting.shift();
    if (next !== undefined) {
      next();
    }
  }

  private fileSize(path: string): number {
    try {
      if (!fs.accessSync(path)) {
        return 0;
      }
      const stat = fs.statSync(path);
      return stat.isFile() ? stat.size : 0;
    } catch (e) {
      return 0;
    }
  }

  /** 从文件按 64KB 分块发送，内存占用与分片大小无关；头与第一块合并写出。 */
  private async sendFile(conn: socket.TCPSocketConnection, header: string, path: string,
    start: number, length: number): Promise<void> {
    let file: fs.File | null = null;
    try {
      file = fs.openSync(path, fs.OpenMode.READ_ONLY);
      const head: Uint8Array = new util.TextEncoder().encodeInto(header);
      let pos: number = start;
      let remaining: number = length;
      let first: boolean = true;
      while (remaining > 0) {
        const want: number = Math.min(64 * 1024, remaining);
        const buf: ArrayBuffer = new ArrayBuffer(want);
        const got: number = fs.readSync(file.fd, buf, { offset: pos, length: want });
        if (got <= 0) {
          break;
        }
        const data: ArrayBuffer = got === want ? buf : buf.slice(0, got);
        if (first) {
          const packet: Uint8Array = new Uint8Array(head.byteLength + got);
          packet.set(head, 0);
          packet.set(new Uint8Array(data), head.byteLength);
          await conn.send({ data: packet.buffer });
          first = false;
        } else {
          await conn.send({ data: data });
        }
        pos += got;
        remaining -= got;
      }
      if (first) {
        await conn.send({ data: header });
      }
    } finally {
      if (file !== null) {
        try {
          fs.closeSync(file);
        } catch (e) {
        }
      }
    }
  }

  /** 分块发送，避免单次超大 ArrayBuffer 写入被底层拒绝；头与正文保持连续。 */
  private async sendAll(conn: socket.TCPSocketConnection, header: string, body: ArrayBuffer): Promise<void> {
    const headBytes: Uint8Array = new util.TextEncoder().encodeInto(header);
    const bodyBytes: Uint8Array = new Uint8Array(body);
    const total: number = headBytes.byteLength + bodyBytes.byteLength;
    const chunk: number = 64 * 1024;
    let offset: number = 0;
    while (offset < total) {
      const end: number = Math.min(offset + chunk, total);
      const part: Uint8Array = new Uint8Array(end - offset);
      let filled: number = 0;
      if (offset < headBytes.byteLength) {
        const hEnd: number = Math.min(end, headBytes.byteLength);
        part.set(headBytes.subarray(offset, hEnd), 0);
        filled = hEnd - offset;
      }
      if (end > headBytes.byteLength) {
        const bStart: number = Math.max(0, offset - headBytes.byteLength);
        const bEnd: number = end - headBytes.byteLength;
        part.set(bodyBytes.subarray(bStart, bEnd), filled);
      }
      await conn.send({ data: part.buffer });
      offset = end;
    }
  }

  private async sleep(ms: number): Promise<void> {
    await new Promise<void>((resolve: () => void): void => {
      setTimeout((): void => {
        resolve();
      }, ms);
    });
  }

  private readFile(path: string): ArrayBuffer | null {
    let file: fs.File | null = null;
    try {
      if (!fs.accessSync(path)) {
        return null;
      }
      const stat = fs.statSync(path);
      if (!stat.isFile() || stat.size <= 0) {
        return null;
      }
      file = fs.openSync(path, fs.OpenMode.READ_ONLY);
      const buf: ArrayBuffer = new ArrayBuffer(stat.size);
      fs.readSync(file.fd, buf);
      return buf;
    } catch (e) {
      console.info('[LMS] read fail ' + path);
      return null;
    } finally {
      if (file !== null) {
        try {
          fs.closeSync(file);
        } catch (e) {
        }
      }
    }
  }
}
