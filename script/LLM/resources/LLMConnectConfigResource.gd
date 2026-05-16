## LLMConnect 运行时配置，可在编辑器中双击 .tres 文件编辑。
##
## 删除条件：当 LLMConnect 配置项全部迁移到其他配置系统时。
class_name LLMConnectConfigResource
extends Resource


## 日志输出级别。SILENT 仅 warning/error，SIMPLE 输出直播文字稿与关键错误，VERBOSE 输出全部请求和内部调试细节。
enum LogLevel { SILENT, SIMPLE, VERBOSE }


## 日志输出级别。
## [code]SILENT[/code]([code]0[/code]) 仅输出 warning/error；[code]SIMPLE[/code]([code]1[/code]) 输出直播文字稿与关键错误；[code]VERBOSE[/code]([code]2[/code]) 输出完整请求体、响应体和内部调试信息。
@export var log_level: LogLevel = LogLevel.SIMPLE

## 是否使用流式传输。
## 流式降低首字延迟，逐 token 通过 [code]on_chunk[/code] 回调返回；非流式等待完整响应后一次性通过 [code]on_complete[/code] 返回。
@export var stream: bool = true
