using Xunit;

// 测试必须串行执行：ProcessRunner 用例会起真实 powershell.exe 子进程，并断言 %TEMP%\ServerToolsGuiPs1
// 无残留目录、以及环境变量 H3C_PS_START 的取值；xUnit 默认按测试类并行，会让这些全局状态互相污染。
[assembly: CollectionBehavior(DisableTestParallelization = true)]
