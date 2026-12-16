# LinguaLink

在 Android Studio 打开 lingual_link 根目录，运行 lib/main.dart。依赖使用 Flutter 3.50.1 和 Dart 3.14。首次打开运行 flutter pub get。

## 查看设计

- Android 手机或窄窗口从学习端 Welcome 开始。宽度达到 900 逻辑像素时，首次加载默认进入 Admin sign in。选择 Chrome 运行可查看网页版。
- 右下角九宫格可打开 Learner、Admin Web、Components 三组目录。放大查看长组件板时可用双指缩放或鼠标滚轮。
- 浏览器地址加 ?screen=21:273 可直达学习端，加 ?screen=76:2077 可打开管理员登录页，加 ?screen=73:895 可打开 KPI 总览。
- 管理端点击 Fill demo credentials，再点击 Sign In。Manage Users 支持切换筛选、打开编辑及封禁原型。学习端可从 Create account 进入匹配、模拟通话和总结。
- Learner 目录中的 Interactive practice demo 保留之前版本的本地练习流程。此附加演示的旧管理入口仍为手机布局。

## 源码结构

- lib/main.dart 加载设计数据，生成 Flutter 文字、输入框、图标、布局、点击区域和页面历史。lib/widgets/figma_pip.dart 控制眼神与挥爪。
- assets/design/screens.json 保存三个 Figma 分区的 129 个顶层项目和组件变体索引。第一项按节点 ID 保存名称、宽、高、分区及图层。各图层依次记录 x、y、宽、高、填色、描边色、圆角、文字或名称、字号、字重、交互、对齐、透明度、SVG 文件列表。第二项把组件状态映射到所属画板和矩形范围。
- assets/design 中的 Noto Sans JP、KR 是设计文字子集，授权见 OFL.txt。Inter 许可见 web/Inter-LICENSE.txt。
- test/frames_test.dart 检查所有画板加载和跳转目标，并验证两个主要流程。test/widget_test.dart 测试保留的练习演示。

## 范围

这是按设计尺寸缩放的交互式前端原型。数据和操作结果用于本地展示，部分按钮仅呈现设计状态。没有连接真实登录、数据库、视频服务、消息服务或管理权限系统。不要输入真实账号密码。设计板和组件状态可从目录直接预览。组件板上的各变体用于对照，有些会复用同一动画。

## 命令

    flutter pub get
    flutter run -d chrome
    flutter test
    flutter build web --no-tree-shake-icons
