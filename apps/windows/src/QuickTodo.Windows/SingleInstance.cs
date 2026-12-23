using System.IO.Pipes;
using System.Text;

namespace QuickTodo.Windows;

/// <summary>
/// 单实例 IPC：第二次启动（双击图标、桌面快捷方式、quicktodo:// 深链）时，
/// 通过命名管道把命令转发给第一个实例，然后自行退出。
/// </summary>
internal static class SingleInstance
{
    private const string PipeName = "QuickTodo.Windows.Ipc";

    public static void Listen(Action<string> onCommand)
    {
        _ = Task.Run(async () =>
        {
            while (true)
            {
                try
                {
                    using var server = new NamedPipeServerStream(
                        PipeName, PipeDirection.In, 1, PipeTransmissionMode.Message, PipeOptions.Asynchronous);
                    await server.WaitForConnectionAsync().ConfigureAwait(false);
                    using var reader = new StreamReader(server, Encoding.UTF8);
                    var command = await reader.ReadToEndAsync().ConfigureAwait(false);
                    if (!string.IsNullOrEmpty(command)) onCommand(command);
                }
                catch
                {
                    return; // 管道断开（应用退出等），停止监听
                }
            }
        });
    }

    public static bool SendCommand(string command)
    {
        for (int attempt = 0; attempt < 2; attempt++)
        {
            try
            {
                using var client = new NamedPipeClientStream(".", PipeName, PipeDirection.Out);
                client.Connect(2000);
                using var writer = new StreamWriter(client, Encoding.UTF8);
                writer.Write(command);
                writer.Flush();
                return true;
            }
            catch
            {
                if (attempt == 0) Thread.Sleep(400);
            }
        }
        return false;
    }
}
