#!/usr/bin/env fish
# ngwg help — print the command reference without resolving Core.

echo "Ngwg — 静态网站生成器

用法：ngwg [--root=目录] <命令> [参数]
      ngwg --help | --version

站点
  build [--include-drafts] [--concurrency N]
      构建站点；默认排除草稿和未到发布时间的文章。
  dev [--port N] [--speed KBPS] [--include-drafts] [--concurrency N]
      启动本机开发服务和实时重载；--speed 模拟响应延迟，非正数关闭。
  init
      在项目根创建 ngwg.yaml 和示例文章；已有配置时拒绝覆盖。
  add [-L 标题] [-T 标签...] [-C 分类...] [-D YYYY-MM-DD]
      创建文章；无参数时打开交互表单，参数模式必须提供 -L。

组件
  plugin install <名称> <来源>   安装插件副本，不修改 ngwg.yaml
  plugin install-all             安装声明的插件、主题必需插件和默认插件
  plugin list                    列出插件副本（别名：ls）
  plugin path                    输出插件存储目录
  plugin remove <名称>           删除插件副本，不删除配置声明（别名：rm）
  plugin update [名称...]        更新指定插件；无名称时更新声明的插件
  plugin update-all              更新声明的插件并补装缺失的默认插件

维护
  update [core|theme [名称...]|plugin [名称...]]
      无目标时更新已有受管副本；core 和指定主题可在缺失时安装。
  lock                           将远程 Git 插件和主题的提交写入 ngwg.lock
  clean                          删除配置指定的 public_dir 和项目 .ngwg/

项目选项
  --root=目录                    项目根目录（默认：当前目录；仅支持等号形式）

日志选项（build、dev、add、init、update、clean）
  --quiet, -q                    仅显示错误和警告
  --verbose, -V                  显示操作跟踪

帮助选项
  --help, -h                     显示此帮助
  --version, -v                  显示 CLI、Core 和 Bun 版本

build / dev 选项
  --concurrency N                并发任务上限（默认：8；必须为正整数）
  --include-drafts               包含草稿和未来发布时间的文章
  --port N                       开发服务端口（默认：4000）
  --speed KBPS                   开发服务响应速度模拟；非正数关闭

别名：new = add；plugins = plugin；未指定命令时显示此帮助。"
