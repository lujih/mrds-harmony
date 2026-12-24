/** 数据模型：与站点页面解析结果一一对应 */

export interface PostItem {
  id: string;
  url: string;
  title: string;
  cover: string;
  author: string;
  dateText: string;
  dateIso: string;
  categories: string;
  badge: string;
}

export interface CategoryInfo {
  slug: string;
  name: string;
  accent: string;
}

export interface ContentBlock {
  kind: string; // 'text' | 'image'
  text: string;
  src: string;
  /** 文本块的分段结构：href 非空表示该段是可点击链接；旧缓存没有此字段时退回 text */
  segments?: ContentSegment[];
}

export interface ContentSegment {
  text: string;
  href: string;
}

export interface PostDetail {
  id: string;
  url: string;
  title: string;
  author: string;
  dateText: string;
  duration: string;
  section: string;
  tags: string[];
  videoUrl: string;
  videoUrls: string[];
  cover: string;
  blocks: ContentBlock[];
  imageCount: number;
}

export interface PageResult {
  items: PostItem[];
  page: number;
  hasMore: boolean;
}

export interface FavoriteRecord {
  item: PostItem;
  savedAt: number;
}

export interface HistoryRecord {
  item: PostItem;
  viewedAt: number;
}

export function emptyItem(): PostItem {
  const p: PostItem = {
    id: '',
    url: '',
    title: '',
    cover: '',
    author: '',
    dateText: '',
    dateIso: '',
    categories: '',
    badge: ''
  };
  return p;
}

export function emptyDetail(): PostDetail {
  const d: PostDetail = {
    id: '',
    url: '',
    title: '',
    author: '',
    dateText: '',
    duration: '',
    section: '',
    tags: [],
    videoUrl: '',
    videoUrls: [],
    cover: '',
    blocks: [],
    imageCount: 0
  };
  return d;
}


export interface CommentItem {
  id: string;
  author: string;
  text: string;
  date: string;
  children: CommentItem[];
  /** 原始楼中楼总数：children 为展示裁剪后的前若干条时用它显示真实条数 */
  childTotal?: number;
}
