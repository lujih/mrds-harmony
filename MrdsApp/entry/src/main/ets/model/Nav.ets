/** 路由参数：ArkTS 不允许无类型对象字面量，统一用类承载 */
export class DetailParams {
  id: string = '';
  url: string = '';
  title: string = '';
  cover: string = '';
  author: string = '';
  dateIso: string = '';
  categories: string = '';
}

export class CategoryParams {
  slug: string = '';
  name: string = '';
}

export class ListParams {
  mode: string = 'favorites';
}

export class PlayerParams {
  url: string = '';
  startMs: number = 0;
  poster: string = '';
  title: string = '';
  id: string = '';
  /** 断点键：多视频时用内容 id + 视频序号，单视频与旧版一致仍为 id */
  resumeId: string = '';
  videoDir: string = '';
}
