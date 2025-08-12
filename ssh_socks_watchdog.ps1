# SSH SOCKS Proxy Watchdog Script - Enhanced Version
# 修复重连问题的改进版本

param(
    [string]$SSHHost = "114.67.176.150",
    [int]$SSHPort = 443,
    [string]$SSHUser = "Administrator",
    [string]$SSHKeyPath = "D:\yundingdata\datapine0730.pem",
    [string]$SOCKSBindAddress = "127.0.0.1",
    [int]$SOCKSPort = 1080,
    [int]$TestInterval = 20,
    [int]$TestTimeout = 10,
    [int]$MaxRetries = 5,
    [int]$RetryDelay = 15,
    [string]$TestURL = "http://httpbin.org/ip",
    [string]$LogFile = "ssh_socks_watchdog.log"
)

# 全局变量
$script:SSHProcess = $null
$script:RetryCount = 0
$script:LastSuccessTime = Get-Date

function Write-Log {
    param([string]$Message)
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logMessage = "$timestamp $Message"
    Write-Host $logMessage
    Add-Content -Path $LogFile -Value $logMessage
}

function Test-SOCKSProxy {
    try {
        Write-Log "Testing SOCKS proxy connectivity..."
        
        # 使用curl测试SOCKS代理
        $curlArgs = @(
            "--socks5", "$SOCKSBindAddress`:$SOCKSPort"
            "--connect-timeout", $TestTimeout
            "--max-time", $TestTimeout
            "--silent"
            "--show-error"
            "--fail"
            $TestURL
        )
        
        $result = & curl @curlArgs 2>&1
        $exitCode = $LASTEXITCODE
        
        if ($exitCode -eq 0) {
            $script:LastSuccessTime = Get-Date
            $script:RetryCount = 0
            Write-Log "SOCKS test OK: $SSHHost"
            return $true
        } else {
            Write-Log "SOCKS test FAILED exit=$exitCode err=$result"
            return $false
        }
    }
    catch {
        Write-Log "SOCKS test ERROR: $($_.Exception.Message)"
        return $false
    }
}

function Test-SSHProcessHealth {
    if ($script:SSHProcess -eq $null) {
        return $false
    }
    
    try {
        # 检查进程是否还在运行
        $process = Get-Process -Id $script:SSHProcess.Id -ErrorAction SilentlyContinue
        if ($process -eq $null) {
            Write-Log "SSH process no longer exists"
            return $false
        }
        
        # 检查进程是否已退出
        if ($script:SSHProcess.HasExited) {
            Write-Log "SSH process has exited with code: $($script:SSHProcess.ExitCode)"
            return $false
        }
        
        return $true
    }
    catch {
        Write-Log "Error checking SSH process health: $($_.Exception.Message)"
        return $false
    }
}

function Stop-SSHProcess {
    if ($script:SSHProcess -ne $null) {
        try {
            if (-not $script:SSHProcess.HasExited) {
                Write-Log "Stopping ssh pid=$($script:SSHProcess.Id)"
                $script:SSHProcess.Kill()
                $script:SSHProcess.WaitForExit(5000)  # 等待5秒
            }
        }
        catch {
            Write-Log "Error stopping SSH process: $($_.Exception.Message)"
        }
        finally {
            $script:SSHProcess.Dispose()
            $script:SSHProcess = $null
        }
    }
    
    # 额外清理：查找并终止可能残留的ssh进程
    try {
        Get-Process -Name "ssh" -ErrorAction SilentlyContinue | Where-Object {
            $_.CommandLine -like "*$SSHHost*" -and $_.CommandLine -like "*$SOCKSPort*"
        } | ForEach-Object {
            Write-Log "Killing orphaned SSH process: $($_.Id)"
            Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
        }
    }
    catch {
        # 忽略清理过程中的错误
    }
}

function Start-SSHProcess {
    # 确保之前的进程已完全停止
    Stop-SSHProcess
    
    # 等待端口释放
    Start-Sleep -Seconds 3
    
    # 检查私钥文件是否存在
    if (-not (Test-Path $SSHKeyPath)) {
        Write-Log "ERROR: SSH key file not found: $SSHKeyPath"
        return $false
    }
    
    # 构建SSH命令参数
    $sshArgs = @(
        "-N"  # 不执行远程命令
        "-D", "$SOCKSBindAddress`:$SOCKSPort"  # SOCKS代理
        "-p", $SSHPort  # SSH端口
        "-i", $SSHKeyPath  # 私钥文件
        "$SSHUser@$SSHHost"  # 用户和主机
        "-o", "ServerAliveInterval=30"  # 缩短心跳间隔
        "-o", "ServerAliveCountMax=3"
        "-o", "TCPKeepAlive=yes"
        "-o", "ExitOnForwardFailure=yes"
        "-o", "StrictHostKeyChecking=no"
        "-o", "UserKnownHostsFile=NUL"
        "-o", "PasswordAuthentication=no"
        "-o", "PreferredAuthentications=publickey"
        "-o", "ConnectTimeout=30"  # 连接超时
        "-o", "BatchMode=yes"  # 批处理模式，避免交互
    )
    
    Write-Log "Starting ssh with args: $($sshArgs -join ' ')"
    
    try {
        # 创建进程启动信息
        $startInfo = New-Object System.Diagnostics.ProcessStartInfo
        $startInfo.FileName = "ssh"
        $startInfo.Arguments = $sshArgs -join ' '
        $startInfo.UseShellExecute = $false
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.CreateNoWindow = $true
        
        # 启动SSH进程
        $script:SSHProcess = [System.Diagnostics.Process]::Start($startInfo)
        Write-Log "SSH process started with PID: $($script:SSHProcess.Id)"
        
        # 等待进程启动并检查状态
        Start-Sleep -Seconds 5
        
        if ($script:SSHProcess.HasExited) {
            $stderr = $script:SSHProcess.StandardError.ReadToEnd()
            $stdout = $script:SSHProcess.StandardOutput.ReadToEnd()
            Write-Log "SSH process exited prematurely with code: $($script:SSHProcess.ExitCode)"
            if ($stderr) { Write-Log "SSH stderr: $stderr" }
            if ($stdout) { Write-Log "SSH stdout: $stdout" }
            return $false
        }
        
        # 等待SOCKS代理启动
        Start-Sleep -Seconds 5
        
        # 测试连接
        Write-Log "Testing SSH connection..."
        for ($i = 1; $i -le 3; $i++) {
            if (Test-SOCKSProxy) {
                Write-Log "SSH connection established successfully"
                return $true
            }
            Write-Log "Connection test $i/3 failed, waiting..."
            Start-Sleep -Seconds 5
        }
        
        Write-Log "SSH connection test failed after startup"
        return $false
    }
    catch {
        Write-Log "Error starting SSH process: $($_.Exception.Message)"
        return $false
    }
}

function Restart-SSHConnection {
    Write-Log "proxy unhealthy; restarting"
    $script:RetryCount++
    
    if ($script:RetryCount -gt $MaxRetries) {
        Write-Log "Maximum retry attempts ($MaxRetries) reached. Stopping watchdog."
        return $false
    }
    
    Write-Log "Retry $script:RetryCount/$MaxRetries after $RetryDelay seconds"
    Start-Sleep -Seconds $RetryDelay
    
    return Start-SSHProcess
}

# 主循环
function Start-Watchdog {
    Write-Log "SSH SOCKS Watchdog starting..."
    Write-Log "Target: $SSHUser@$SSHHost`:$SSHPort"
    Write-Log "SOCKS Proxy: $SOCKSBindAddress`:$SOCKSPort"
    Write-Log "Test interval: $TestInterval seconds"
    
    # 初始启动SSH连接
    if (-not (Start-SSHProcess)) {
        Write-Log "Failed to establish initial SSH connection"
        return
    }
    
    # 主监控循环
    while ($true) {
        try {
            Start-Sleep -Seconds $TestInterval
            
            # 检查SSH进程健康状态
            if (-not (Test-SSHProcessHealth)) {
                Write-Log "SSH process is not healthy"
                if (-not (Restart-SSHConnection)) {
                    break
                }
                continue
            }
            
            # 测试SOCKS代理
            if (-not (Test-SOCKSProxy)) {
                if (-not (Restart-SSHConnection)) {
                    break
                }
                continue
            }
            
            # 检查是否长时间没有成功测试
            $timeSinceLastSuccess = (Get-Date) - $script:LastSuccessTime
            if ($timeSinceLastSuccess.TotalMinutes -gt 10) {
                Write-Log "No successful test for $($timeSinceLastSuccess.TotalMinutes) minutes, restarting"
                if (-not (Restart-SSHConnection)) {
                    break
                }
            }
        }
        catch {
            Write-Log "Watchdog loop error: $($_.Exception.Message)"
            Start-Sleep -Seconds 30
        }
    }
}

# 清理函数
function Cleanup {
    Write-Log "Cleaning up..."
    Stop-SSHProcess
}

# 注册清理事件
Register-EngineEvent PowerShell.Exiting -Action { Cleanup }

# 启动看门狗
try {
    Start-Watchdog
}
finally {
    Cleanup
}