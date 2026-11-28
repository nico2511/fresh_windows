#Requires -Version 5.1
BeforeAll {
    $stubNames = @(
        'Get-NetAdapter',
        'Set-DnsClientServerAddress',
        'Get-DnsClientDohServerAddress',
        'Add-DnsClientDohServerAddress',
        'Set-DnsClientDohServerAddress'
    )
    foreach ($name in $stubNames) {
        if (-not (Get-Command $name -ErrorAction SilentlyContinue)) {
            $stub = [scriptblock]::Create("function global:$name { }")
            . $stub
        }
    }
    $root = Split-Path (Split-Path $PSCommandPath -Parent) -Parent
    . (Join-Path $root 'scripts/lib/Launcher-WinUtil.ps1')
}

Describe 'Set-FreshWindowsDns' {
    BeforeEach {
        $script:setDnsV4 = $null
        $script:setDnsV6 = $null
        $script:dohCalls = @()

        Mock Get-NetAdapter {
            [PSCustomObject]@{ Name = 'Ethernet-Test'; Status = 'Up'; ifIndex = 7 }
        }
        Mock Set-DnsClientServerAddress {
            param(
                $InterfaceIndex,
                $ServerAddresses
            )
            if ($ServerAddresses -contains '86.54.11.1') {
                $script:setDnsV4 = @($ServerAddresses)
            }
            if ($ServerAddresses -contains '2a13:1001::86:54:11:1') {
                $script:setDnsV6 = @($ServerAddresses)
            }
        }
        Mock Get-Command {
            param(
                $Name,
                $ErrorAction,
                $All,
                $CommandType,
                $Module,
                $ListImported
            )
            if ($Name -eq 'Add-DnsClientDohServerAddress') {
                return [PSCustomObject]@{ Name = 'Add-DnsClientDohServerAddress'; CommandType = 'Function' }
            }
            $params = @{}
            if ($PSBoundParameters.ContainsKey('Name')) { $params.Name = $Name }
            if ($PSBoundParameters.ContainsKey('ErrorAction')) { $params.ErrorAction = $ErrorAction }
            if ($PSBoundParameters.ContainsKey('All')) { $params.All = $All }
            Microsoft.PowerShell.Core\Get-Command @params
        }
        Mock Get-DnsClientDohServerAddress { $null }
        Mock Add-DnsClientDohServerAddress {
            param(
                $ServerAddress,
                $DohTemplate,
                $AllowFallbackToUdp,
                $AutoUpgrade
            )
            $script:dohCalls += [PSCustomObject]@{
                ServerAddress      = $ServerAddress
                DohTemplate        = $DohTemplate
                AllowFallbackToUdp = $AllowFallbackToUdp
                AutoUpgrade        = $AutoUpgrade
            }
        }
        Mock Set-DnsClientDohServerAddress {
            param(
                $ServerAddress,
                $DohTemplate,
                $AllowFallbackToUdp,
                $AutoUpgrade
            )
            $script:dohCalls += [PSCustomObject]@{
                ServerAddress      = $ServerAddress
                DohTemplate        = $DohTemplate
                AllowFallbackToUdp = $AllowFallbackToUdp
                AutoUpgrade        = $AutoUpgrade
            }
        }
    }

    It 'applique DNS4EU Protective (IPv4, IPv6, DoH) sans adresse Quad9' {
        Set-FreshWindowsDns

        $script:setDnsV4 | Should -BeExactly @('86.54.11.1', '86.54.11.201')
        $script:setDnsV6 | Should -BeExactly @('2a13:1001::86:54:11:1', '2a13:1001::86:54:11:201')

        $dohIps = @($script:dohCalls | ForEach-Object { $_.ServerAddress })
        $dohIps.Count | Should -Be 4
        $dohIps | Should -Contain '86.54.11.1'
        $dohIps | Should -Contain '86.54.11.201'
        $dohIps | Should -Contain '2a13:1001::86:54:11:1'
        $dohIps | Should -Contain '2a13:1001::86:54:11:201'
        $dohIps | Should -Not -Contain '9.9.9.9'
        $dohIps | Should -Not -Contain '149.112.112.112'

        ($script:dohCalls | Select-Object -ExpandProperty DohTemplate -Unique) |
            Should -BeExactly 'https://protective.joindns4.eu/dns-query'
        ($script:dohCalls | Select-Object -ExpandProperty AllowFallbackToUdp -Unique) | Should -Be $true
        ($script:dohCalls | Select-Object -ExpandProperty AutoUpgrade -Unique) | Should -Be $true
    }
}