# SSH SOCKS Watchdog Script - 修复版本

这是一个改进的SSH SOCKS代理看门狗脚本，修复了原版本中SSH连接终止后无法重连的问题。

## 主要问题修复

根据您提供的日志分析，原脚本存在以下问题：

1. **SSH进程立即退出** - SSH process exited prematurely
2. **重试机制不可靠** - 重连尝试失败后没有适当的错误处理
3. **缺乏进程健康检查** - 没有检查SSH进程的实际状态
4. **端口释放问题** - 进程终止后端口可能未立即释放

## 修复内容

### 1. 增强的进程管理
- 添加了 `Test-SSHProcessHealth()` 函数来检查SSH进程状态
- 改进的 `Stop-SSHProcess()` 函数确保进程完全终止
- 清理残留的SSH进程，防止端口占用

### 2. 更好的错误处理
- 捕获和记录SSH进程的标准输出和错误输出
- 添加了详细的错误日志记录
- 在重启前等待端口释放

### 3. 改进的重连逻辑
- 缩短ServerAliveInterval（60秒→30秒）提早发现连接问题
- 添加ConnectTimeout和BatchMode选项
- 增加连接建立后的验证机制

### 4. 增强的监控机制
- 双重检查：进程健康状态 + SOCKS代理测试
- 添加长时间无成功测试的检测（10分钟阈值）
- 更详细的日志记录

## 使用方法

### 基本用法
```powershell
.\ssh_socks_watchdog.ps1
```

### 自定义参数
```powershell
.\ssh_socks_watchdog.ps1 -SSHHost "your.server.com" -SSHPort 22 -SSHUser "username" -SSHKeyPath "C:\path\to\your\key.pem"
```

### 所有可配置参数
```powershell
.\ssh_socks_watchdog.ps1 `
    -SSHHost "114.67.176.150" `
    -SSHPort 443 `
    -SSHUser "Administrator" `
    -SSHKeyPath "D:\yundingdata\datapine0730.pem" `
    -SOCKSBindAddress "127.0.0.1" `
    -SOCKSPort 1080 `
    -TestInterval 20 `
    -TestTimeout 10 `
    -MaxRetries 5 `
    -RetryDelay 15 `
    -TestURL "http://httpbin.org/ip" `
    -LogFile "ssh_socks_watchdog.log"
```

## 参数说明

| 参数 | 默认值 | 说明 |
|------|--------|------|
| SSHHost | 114.67.176.150 | SSH服务器地址 |
| SSHPort | 443 | SSH服务器端口 |
| SSHUser | Administrator | SSH用户名 |
| SSHKeyPath | D:\yundingdata\datapine0730.pem | SSH私钥文件路径 |
| SOCKSBindAddress | 127.0.0.1 | SOCKS代理绑定地址 |
| SOCKSPort | 1080 | SOCKS代理端口 |
| TestInterval | 20 | 测试间隔（秒） |
| TestTimeout | 10 | 测试超时（秒） |
| MaxRetries | 5 | 最大重试次数 |
| RetryDelay | 15 | 重试延迟（秒） |
| TestURL | http://httpbin.org/ip | 测试URL |
| LogFile | ssh_socks_watchdog.log | 日志文件名 |

## 故障排除

### 1. SSH密钥权限问题
确保私钥文件权限正确：
```powershell
# 在PowerShell中设置文件权限
icacls "D:\yundingdata\datapine0730.pem" /inheritance:r /grant:r "$env:USERNAME:R"
```

### 2. 防火墙问题
确保本地防火墙允许SOCKS端口（默认1080）：
```powershell
New-NetFirewallRule -DisplayName "SOCKS Proxy" -Direction Inbound -Protocol TCP -LocalPort 1080 -Action Allow
```

### 3. 网络连接问题
检查到SSH服务器的网络连接：
```powershell
Test-NetConnection -ComputerName 114.67.176.150 -Port 443
```

### 4. SSH客户端问题
确保系统中安装了SSH客户端：
```powershell
# Windows 10/11 通常已包含OpenSSH客户端
ssh -V
```

## 日志分析

脚本会生成详细的日志文件，包含：
- 连接状态测试结果
- SSH进程启动/停止信息
- 错误详情和重试尝试
- 进程健康状态检查

监控日志以了解连接状态：
```powershell
Get-Content ssh_socks_watchdog.log -Tail 10 -Wait
```

## 与原版本的区别

相比原版本，修复版本具有以下优势：
1. **更可靠的重连机制** - 修复了"SSH process exited prematurely"问题
2. **更好的进程管理** - 防止僵尸进程和端口占用
3. **增强的错误处理** - 提供更详细的错误信息
4. **改进的监控逻辑** - 双重检查确保连接可用性
5. **更强的稳定性** - 处理各种边缘情况和网络问题
