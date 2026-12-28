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

/**
 * 短视频流（竖向全屏视频流）条目：列表页元信息 + 详情页解析出的可播放地址。
 * 只有确认带视频的条目才会进入视频流数据源，图集/公告在加载阶段被过滤。
 */
export class ShortVideoItem {
  id: string = '';
  url: string = '';
  title: string = '';
  cover: string = '';
  author: string = '';
  dateText: string = '';
  dateIso: string = '';
  categories: string = '';
  videoUrl: string = '';
  videoCount: number = 1;

  static fromPost(item: PostItem, videoUrl: string, videoCount: number): ShortVideoItem {
    const out: ShortVideoItem = new ShortVideoItem();
    out.id = item.id;
    out.url = item.url;
    out.title = item.title;
    out.cover = item.cover;
    out.author = item.author;
    out.dateText = item.dateText;
    out.dateIso = item.dateIso;
    out.categories = item.categories;
    out.videoUrl = videoUrl;
    out.videoCount = videoCount > 0 ? videoCount : 1;
    return out;
  }

  postItem(): PostItem {
    const out: PostItem = {
      id: this.id,
      url: this.url,
      title: this.title,
      cover: this.cover,
      author: this.author,
      dateText: this.dateText,
      dateIso: this.dateIso,
      categories: this.categories,
      badge: ''
    };
    return out;
  }
}
