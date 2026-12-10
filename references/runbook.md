# 运行方法

## Windows 实时窗口采集

先停在目标视频片头，确认倍速、时长和连播状态。只采集明确授权的窗口，别切换标签。通过标题核对窗口十进制句柄：

    Get-Process | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object MainWindowHandle,MainWindowTitle

在独立 PowerShell 会话开始采集（句柄与时限是示例）：

    .\scripts\capture-window.ps1 -WindowHandle 123456 -RunDir .\runs\episode-01 -MaxSeconds 80

若要裁掉地址栏，可传 -Crop width:height:x:y，基于 640×512 画面。首帧出现后开始播放并记录 UTC；用播放器的已播时长除以倍速可倒推实际开始时间。另开一个会话持续分批，例如源 105.6 秒、2×、0.5 秒采样共 106 帧：

    .\scripts\publish-batches.ps1 -RunDir .\runs\episode-01 -PlayStartedUtc '2026-01-01T12:00:00Z' -ExpectedFrames 106

按文件写入时刻对齐，源时间是估计值；有缓冲或跳转须核对播放器并补采。读完所需批次后，在本次目录创建 stop.flag。脚本也会在窗口标题变化、FFmpeg 退出或达到时限时停止。

## 已有授权的本地视频

    New-Item -ItemType Directory -Force .\runs\local-01\raw
    ffmpeg -hide_banner -readrate 2 -i ".\input.mp4" -an -vf "fps=1:start_time=0:round=up,scale=640:-2" -q:v 4 -f image2 -atomic_writing 1 ".\runs\local-01\raw\f%06d.jpg"

用 publish-batches.ps1，传 -First 1、-ExpectedFrames 和目录。删除 -readrate 2 则全速离线处理。计划帧数为 ceil(源时长 / (倍速 × 抽样间隔))；若实际帧数不同，核对首末内容，不伪造补帧。

## 并行识图与验收

sheets/batchNNN.json 一出现就可分派；配套 JPG 已完整写入。阅读每格，结果写到 reviews/batchNNN.json：

    [{"frame":0,"note":"白屏标题"},{"frame":1,"note":"同画面，字幕出现"}]

空白凑格不是帧；真实黑帧仍记录。逐格阅读后运行：

    .\scripts\verify-coverage.ps1 -RunDir .\runs\episode-01

验收编号并不等于证实连续播放。分别记录开播、首批读完、最后采样、最后一批读完。用 scripts/smoke-test.ps1 做合成素材自测；它不运行模型、不测音频。
