import { CommentItem } from '../model/Models';
import { HtmlUtil } from '../common/HtmlUtil';
import { HttpClient } from '../net/HttpClient';
import { SiteService } from './SiteService';
import { Diag } from './Diag';

/** 站点评论服务：从 SiteService 拆出，独立负责评论拉取/提交/解析 */
export class CommentService {
  static lastError: string = '';
  private static readonly MAX_DEPTH: number = 6;
  /** 列表单行最多携带的回复数：评论可能带数千条楼中楼，全量复制进组件会阻塞主线程 */
  static readonly ROW_CHILD_CAP: number = 8;

  /** 运行时校验并转换单条评论；非法条目/字段返回 null，由上层跳过 */
  private static toComment(raw: Object | null | undefined, fallbackId: string,
    depth: number): CommentItem | null {
    try {
      if (raw === undefined || raw === null || typeof raw !== 'object' || raw instanceof Array) {
        return null;
      }
      const rec: Record<string, Object> = raw as Record<string, Object>;
      let id: string = fallbackId;
      const rawCoid: Object | undefined = rec['coid'];
      if (rawCoid !== undefined && rawCoid !== null) {
        if (typeof rawCoid === 'number') {
          if (!isFinite(rawCoid as number)) {
            return null;
          }
          id = (rawCoid as number).toString();
        } else if (typeof rawCoid === 'string') {
          id = rawCoid as string;
        } else {
          return null;
        }
      }
      let author: string = '匿名';
      const rawAuthor: Object | undefined = rec['author'];
      if (rawAuthor !== undefined && rawAuthor !== null) {
        if (typeof rawAuthor !== 'string') {
          return null;
        }
        author = rawAuthor as string;
      }
      let text: string = '';
      const rawText: Object | undefined = rec['text'];
      if (rawText !== undefined && rawText !== null) {
        if (typeof rawText !== 'string') {
          return null;
        }
        text = rawText as string;
      }
      let date: string = '';
      const rawDate: Object | undefined = rec['date'];
      if (rawDate !== undefined && rawDate !== null) {
        if (typeof rawDate !== 'string') {
          return null;
        }
        date = rawDate as string;
      }
      const rawChildren: Object | undefined = rec['children'];
      if (rawChildren !== undefined && rawChildren !== null && !(rawChildren instanceof Array)) {
        return null;
      }
      const kids: CommentItem[] = [];
      if (rawChildren !== undefined && rawChildren !== null && depth < CommentService.MAX_DEPTH) {
        const children: Object[] = rawChildren as Object[];
        for (let i = 0; i < children.length; i++) {
          const child: CommentItem | null =
            CommentService.toComment(children[i], fallbackId + '-' + i.toString(), depth + 1);
          if (child !== null) {
            kids.push(child);
          }
        }
      }
      return {
        id: id,
        author: author,
        text: HtmlUtil.strip(text),
        date: date,
        children: kids
      };
    } catch (e) {
      return null;
    }
  }

  static async load(id: string): Promise<CommentItem[]> {
    CommentService.lastError = '';
    const out: CommentItem[] = [];
    try {
      const txt: string = await SiteService.fetchText('/comment/' + id + '.json');
      const parsed: Object | null = JSON.parse(txt) as Object | null;
      if (parsed === null || !(parsed instanceof Array)) {
        throw new Error('评论数据格式错误');
      }
      const arr: Object[] = parsed as Object[];
      for (let i = 0; i < arr.length; i++) {
        const item: CommentItem | null = CommentService.toComment(arr[i], i.toString(), 0);
        if (item !== null) {
          out.push(item);
        }
      }
    } catch (e) {
      CommentService.lastError = (e as Error).message ?? '评论加载失败';
      Diag.commentFail(CommentService.lastError);
      console.warn('load comments failed ' + JSON.stringify(e));
    }
    return CommentService.capForList(out);
  }

  /** 楼中楼只保留前 ROW_CHILD_CAP 条的一层纯文本，避免把整棵回复树复制进每个列表行 */
  private static capForList(list: CommentItem[]): CommentItem[] {
    const out: CommentItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const c: CommentItem = list[i];
      if (c.children.length === 0) {
        out.push(c);
        continue;
      }
      const kids: CommentItem[] = [];
      const limit: number = Math.min(c.children.length, CommentService.ROW_CHILD_CAP);
      for (let k = 0; k < limit; k++) {
        const child: CommentItem = c.children[k];
        kids.push({ id: child.id, author: child.author, text: child.text, date: child.date, children: [] });
      }
      out.push({
        id: c.id,
        author: c.author,
        text: c.text,
        date: c.date,
        children: kids,
        childTotal: c.children.length
      });
    }
    return out;
  }

  static async post(id: string, author: string, text: string): Promise<boolean> {
    CommentService.lastError = '';
    const base: string = SiteService.resolvedBase();
    try {
      const resp: string = await HttpClient.postCommentForm(base + '/archives/' + id + '/comment',
        author, text, base + '/archives/' + id + '/');
      const parsed: Object | null = JSON.parse(resp) as Object | null;
      if (parsed === null || typeof parsed !== 'object' || parsed instanceof Array) {
        return false;
      }
      const rec: Record<string, Object> = parsed as Record<string, Object>;
      const status: Object | undefined = rec['status'];
      if (typeof status === 'number') {
        return status === 1;
      }
      if (typeof status === 'string') {
        return (status as string).trim() === '1';
      }
      return false;
    } catch (e) {
      CommentService.lastError = (e as Error).message ?? '评论提交失败';
      Diag.commentFail(CommentService.lastError);
      console.warn('post comment failed ' + JSON.stringify(e));
      return false;
    }
  }
}
