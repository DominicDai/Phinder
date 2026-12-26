# Phinder 开发约定

- 开始工作前阅读 README.md 和 docs/PRODUCT.md，核对当前版本、已知限制及工作区变更。
- 每次功能迭代或修复都在同一提交更新 docs/PRODUCT.md，记录实际变化、验证结果、未验证项与下一步。未发布的变化放在“待发布”中。发布时同步 Info.plist 和 README.md。
- 运行 bash Scripts/check-version.sh 和 git diff --check。代码变更按影响范围运行 bash Scripts/test.sh 和 bash Scripts/package.sh。说明未能执行的检查。
- 文件操作和媒体处理测试仅使用临时数据或获准使用的副本。仓库不收录用户素材、证书和密钥。
