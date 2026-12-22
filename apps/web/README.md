# QuickTodo 网页版

返回 [项目总览](../README.md)。

在线版是一个单页 HTML：`index.html`。它由 [server/sync_server.py](../../server/sync_server.py) 在 `/` 与 `/index.html` 提供；服务端优先读取本目录的文件，单独部署脚本时回退到内嵌 PAGE。

## 功能

- 输入用户名即可新增/编辑/完成/归档/恢复任务
- 管理 `#` 标签和进度清单，按状态筛选和排序
- 修改自动同步到使用同一同步服务端、同一用户名的桌面客户端
- 打开服务端的 `/share/<token>` 是只读分享页（7 天有效，不含用户名，过期/无效返回 404）；页面有「导入到 QuickTodo」按钮，通过 `quicktodo://import?link=…` 唤起 macOS 客户端导入

## 访问

    # 在仓库根目录
    cd server && python3 sync_server.py --port 8787

然后打开 `http://服务器地址:8787/`；可用 `?user=用户名` 预填用户名。接口协议与部署说明见 [server/README.md](../../server/README.md)。