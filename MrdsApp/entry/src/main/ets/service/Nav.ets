/**
 * 全局路由栈句柄：HdsNavigation 根容器在 Index.aboutToAppear 里 bind 一次，
 * 深层组件（信息流卡片、我的页列表）直接 Nav.push(name, params)，
 * 避免逐层 @Provide/@Consume。
 */
export class Nav {
  static stack: NavPathStack | null = null;

  static bind(stack: NavPathStack): void {
    Nav.stack = stack;
  }

  static push(name: string, param: Object): void {
    if (Nav.stack !== null) {
      Nav.stack.pushPath(new NavPathInfo(name, param));
    }
  }

  static pop(): void {
    if (Nav.stack !== null) {
      Nav.stack.pop();
    }
  }

  static size(): number {
    return Nav.stack !== null ? Nav.stack.size() : 0;
  }
}
