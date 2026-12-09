# MCP Fixture Check

把一份完整的 MCP `tools/list` 响应和若干已保存的 `tools/call` 响应放在同一个 JSON 文件，离线检查成功响应的 `structuredContent` 是否符合工具声明的 `outputSchema`。适用于在 CI 中复验示例或定位 SDK 升级造成的输出变化。

## 运行

需要 MoonBit 2026-11-26 或兼容工具链。首次运行会下载已固定版本的依赖。检查样例时只读取本地文件。

```sh
moon update
moon run cmd/main --target native -- examples/pass.json
moon run cmd/main --target native -- examples/fail.json
```

| 退出码 | 含义 |
| --- | --- |
| 0 | 至少一个案例完成校验，并且没有失败项 |
| 1 | 有响应不符合 schema，缺少结构化结果，或引用了未知工具 |
| 2 | 文件或 schema 无法解析，输入不完整，或所有案例都跳过 |

## 运行测试

```sh
moon fmt --check
moon test --target native
sh check-examples.sh
```

CLI 回归脚本使用 Python 3 检查 JSON 报告，覆盖通过、失败、全部跳过、缺文件、覆盖检查、多套件和候选清单回放。GitHub Actions 会在 Linux 上运行这些检查。

在 CI 中可加 `--require-coverage`，要求每个声明输出 Schema 的工具都有至少一个通过的正常响应。预期错误、跳过和不合规响应不能满足覆盖要求。

加 `--json` 可输出一份 JSON 报告，包含输入文件名、退出码、逐项结果和套件读取错误，便于 CI 归档或二次处理。

可以一次传多个文件。工具按输入顺序完整检查并汇总。退出码按 2、1、0 的优先级合并。多文件 JSON 在 `reports` 数组中逐份保留报告。

## 发布前复放历史调用

先按原有工具清单重跑基线，再把同一批响应对照候选版本的 `tools/list` 重放。下面的样例在原清单验证成功，候选版把库存数量改成字符串后，旧响应会在 `/quantity` 报类型不匹配。

```sh
moon run cmd/main --target native -- examples/pass.json
moon run cmd/main --target native -- --json --tools-list=examples/candidate-tools.json examples/pass.json
```

## 样例格式

- `toolsList` 放完整的 JSON-RPC `tools/list` 响应，或按采集顺序排列的完整响应数组。中间页须包含互不重复的非空 `nextCursor`，末页须省略。
- 每个 `cases` 元素都有独立的 `name`、工具名 `tool` 和完整的 JSON-RPC `response`。
- 有原始调用记录时，可为案例添加完整的 `request`。工具会核对方法、工具名以及请求与响应的 ID，并用已声明的 `inputSchema` 校验 `params.arguments`。未传参数时按空对象校验。
- 负向用例可声明 `"expect": "tool-error"`，或同时声明 `"expect": "rpc-error"` 与整数 `errorCode`。错误层级和协议错误码须与预期一致。
- 工具错误响应 `isError: true` 和无 `outputSchema` 的工具会标记为跳过。成功响应缺失 `structuredContent` 会失败。显式 JSON `null` 按 schema 校验。
- 错误报告列出案例、JSON Pointer 和违反的关键字。工具读取本地文件并复用 `colmugx/json-schema` 进行验证，外部 schema 引用需要先在本地解析。

示例数据为合成数据。分享真实用例前，应删除记录中的凭证和业务数据。

[MCP 结构化输出说明](https://php.sdk.modelcontextprotocol.io/servers/tools/) · [MoonBit JSON Schema 验证器及范围](https://mooncakes.io/docs/colmugx/json-schema)

## 许可证

[MIT](LICENSE)
