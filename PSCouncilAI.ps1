
<#
.SYNOPSIS
    Multi-agent "LLM Council" orchestration in PowerShell 5.1 with numeric peer review and Chairman synthesis.
    PowerShell 5.1 adaptation of the LLM Council project (https://github.com/karpathy/llm-council).
.DESCRIPTION
    Implements a three-stage workflow inspired by the LLM Council project across multiple AI providers (Google, Groq, and Requesty),
    with TLS 1.2 compatibility, HTTP/UTF-8 diagnostics, a multiline WinForms prompt window, and final output
    to a Markdown (.md) file with 80-character word wrapping and a ranking table at the end.
    - Stage 1 (Council members): sends the initial prompt to 4 models (~30B) through Invoke-AIProvider.
    - Stage 2 (Anonymous peer review): each council member evaluates the other 3 responses with an integer score from 1 to 10
      in JSON format; the script validates and aggregates the scores, then calculates the ranking in descending order.
    - Stage 3 (Chairman): sends the responses, already sorted by score, and their justifications to a model
      with 120B parameters (openai/gpt-oss-120b on Groq) for the weighted final synthesis.
.NOTES
    Environment: Windows PowerShell 5.1 / PowerShell ISE
    Providers:   Google (Gemini), Groq (Qwen, GPT-OSS 120B), Requesty (Nemotron, Gemma)
    Output:      Console + optional UTF-8 with BOM .md file (80 columns + ranking table)
    NOTE: Requires free API keys (subject to usage limits). Create an account with Google, Groq, and Requesty.
    
    - Google AI Studio: https://aistudio.google.com/
    - Groq Console:     https://console.groq.com/
    - Requesty:         https://app.requesty.ai/
#>
# ============================================================
# API KEY CONFIGURATION - LOAD FROM .env
# ============================================================
# The .env file must be in the same folder as this script.
# Copy .env.example to .env and enter your personal API keys.
# Never publish the real .env file.
# ============================================================
$EnvFile = Join-Path $PSScriptRoot ".env"

if (-not (Test-Path -LiteralPath $EnvFile -PathType Leaf)) {
    Write-Host "ERROR: .env file not found: $EnvFile" -ForegroundColor Red
    Write-Host "Copy .env.example to .env and enter your API keys." -ForegroundColor Yellow
    return
}

$EnvValues = @{}

foreach ($Line in Get-Content -LiteralPath $EnvFile) {
    $TrimmedLine = $Line.Trim()
    # Ignore blank lines and comments
    if ([string]::IsNullOrWhiteSpace($TrimmedLine) -or $TrimmedLine.StartsWith("#")) {
        continue
    }
    # Split at the first '=' character
    $SeparatorIndex = $TrimmedLine.IndexOf("=")
    if ($SeparatorIndex -le 0) {
        continue
    }
    $Name = $TrimmedLine.Substring(0, $SeparatorIndex).Trim()
    $Value = $TrimmedLine.Substring($SeparatorIndex + 1).Trim()
    # Remove matching surrounding single or double quotes
    if ($Value.Length -ge 2) {
        if (($Value.StartsWith('"') -and $Value.EndsWith('"')) -or
            ($Value.StartsWith("'") -and $Value.EndsWith("'"))) {
            $Value = $Value.Substring(1, $Value.Length - 2)
        }
    }
    $EnvValues[$Name] = $Value
}
$ApiKeyGoogle = [string]$EnvValues["ApiKeyGoogle"]
$ApiKeyGroq = [string]$EnvValues["ApiKeyGroq"]
$ApiKeyRequesty = [string]$EnvValues["ApiKeyRequesty"]
$OutputLanguage = [string]$EnvValues["OutputLanguage"]
$TimeoutSec = [int]$EnvValues["TimeoutSec"]
$MaxRetries = [int]$EnvValues["MaxRetries"]
$MissingKeys = @()
if ([string]::IsNullOrWhiteSpace($ApiKeyGoogle)) { $MissingKeys += "ApiKeyGoogle" }
if ([string]::IsNullOrWhiteSpace($ApiKeyGroq)) { $MissingKeys += "ApiKeyGroq" }
if ([string]::IsNullOrWhiteSpace($ApiKeyRequesty)) { $MissingKeys += "ApiKeyRequesty" }
if ([string]::IsNullOrWhiteSpace($OutputLanguage)) { $MissingKeys += "OutputLanguage" }
if ($MissingKeys.Count -gt 0) {
    Write-Host ("ERROR: Missing or empty API key(s) in .env: {0}" -f ($MissingKeys -join ", ")) -ForegroundColor Red
    return
}

# ============================================================
# TLS 1.2 (PS 5.1 / .NET Framework)
# ============================================================
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8
# ============================================================
# PROVIDER, MODEL, AND ENDPOINT CONFIGURATION
# ============================================================
$ProviderGoogle    = "Google"
$ProviderGroqA     = "Groq"
$ProviderGroqB     = "Groq"
$ProviderRequestyA = "Requesty"
$ProviderRequestyB = "Requesty"
$ModelGoogle       = "gemini-3.5-flash-lite"
$ModelGroqA        = "qwen/qwen3.8-27b"
$ModelGroqB        = "openai/gpt-oss-120b"
$ModelRequestyA    = "nvidia/nemotron-3.5-lightning-30b-a3b"
$ModelRequestyB    = "google/gemma-4-31b-it"
$EndpointGoogle    = "https://generativelanguage.googleapis.com/v1beta/models/{0}:generateContent"
$EndpointGroqA     = "https://api.groq.com/openai/v1/chat/completions"
$EndpointGroqB     = "https://api.groq.com/openai/v1/chat/completions"
$EndPointRequestyA = "https://router.requesty.ai/v1/chat/completions"
$EndPointRequestyB = "https://router.requesty.ai/v1/chat/completions"

Clear-Host
Write-host ("Output language selected : " + $OutputLanguage)
Write-host ("Timeout in seconds : " + $TimeoutSec)
Write-Host ("Max retry : " + $MaxRetries)
# ============================================================
# PROMPT (MULTILINE WINFORMS WINDOW - CTRL+ENTER = OK)
# ============================================================
$DefaultPrompt = "Meaning of the term inference"
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$Form = New-Object System.Windows.Forms.Form
$Form.Text = "LLM Council - Prompt"
$Form.Size = New-Object System.Drawing.Size(600, 300)
$Form.MinimumSize = New-Object System.Drawing.Size(420, 220)
$Form.StartPosition = "CenterScreen"
$Form.FormBorderStyle = "Sizable"
$Form.MaximizeBox = $false
$Form.MinimizeBox = $false
$Form.TopMost = $true
$Form.KeyPreview = $true
$Label = New-Object System.Windows.Forms.Label
$Label.Location = New-Object System.Drawing.Point(14, 12)
$Label.Size = New-Object System.Drawing.Size(555, 22)
$Label.Anchor = "Top,Left,Right"
$Label.Text = "Enter or edit the prompt (Enter = new line, Ctrl+Enter = OK, Esc = Cancel):"
$Form.Controls.Add($Label)
$TextBox = New-Object System.Windows.Forms.TextBox
$TextBox.Location = New-Object System.Drawing.Point(14, 38)
$TextBox.Size = New-Object System.Drawing.Size(556, 168)
$TextBox.Anchor = "Top,Bottom,Left,Right"
$TextBox.Multiline = $true
$TextBox.AcceptsReturn = $true
$TextBox.ScrollBars = "Vertical"
$TextBox.Font = New-Object System.Drawing.Font("Consolas", 10)
$TextBox.Text = $DefaultPrompt
$TextBox.SelectAll()
$Form.Controls.Add($TextBox)
$BtnOk = New-Object System.Windows.Forms.Button
$BtnOk.Location = New-Object System.Drawing.Point(392, 218)
$BtnOk.Size = New-Object System.Drawing.Size(86, 30)
$BtnOk.Anchor = "Bottom,Right"
$BtnOk.Text = "OK"
$BtnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
$Form.Controls.Add($BtnOk)
$BtnCancel = New-Object System.Windows.Forms.Button
$BtnCancel.Location = New-Object System.Drawing.Point(484, 218)
$BtnCancel.Size = New-Object System.Drawing.Size(86, 30)
$BtnCancel.Anchor = "Bottom,Right"
$BtnCancel.Text = "Cancel"
$BtnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
$Form.CancelButton = $BtnCancel
$Form.Controls.Add($BtnCancel)
# Ctrl+Enter confirms; Esc cancels (even when the TextBox has focus)
$TextBox.Add_KeyDown({
    param($sender, $e)
    if ($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::Return) {
        $e.SuppressKeyPress = $true
        $Form.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $Form.Close()
    }
    elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) {
        $e.SuppressKeyPress = $true
        $Form.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
        $Form.Close()
    }
})
# Focus the TextBox when the window opens so Ctrl+Enter works immediately
$Form.Add_Shown({
    $TextBox.Focus()
    $TextBox.SelectAll()
})
$DialogResult = $Form.ShowDialog()
$Form.Dispose()
if ($DialogResult -ne [System.Windows.Forms.DialogResult]::OK) {
    Write-Host "Operation cancelled by the user. Script stopped." -ForegroundColor Yellow
    return
}
$Prompt = $TextBox.Text.Trim()
if ([string]::IsNullOrWhiteSpace($Prompt)) {
    $Prompt = $DefaultPrompt
}
# Quick API key check (without exposing the key values)
Write-Host ("API keys detected -> Google: {0} | Groq: {1} | Requesty: {2}" -f `
    $(if ([string]::IsNullOrWhiteSpace($ApiKeyGoogle)) { "NO" } else { "OK ($($ApiKeyGoogle.Length))" }), `
    $(if ([string]::IsNullOrWhiteSpace($ApiKeyGroq)) { "NO" } else { "OK ($($ApiKeyGroq.Length))" }), `
    $(if ([string]::IsNullOrWhiteSpace($ApiKeyRequesty)) { "NO" } else { "OK ($($ApiKeyRequesty.Length))" })) -ForegroundColor DarkCyan

# ============================================================
# PROVIDER QUERY FUNCTION (INDIVIDUAL PROVIDER IF BLOCKS)
# ============================================================
function Invoke-AIProvider {
    param(
        [string]$Id,
        [string]$Provider,
        [string]$ApiKey,
        [string]$Model,
        [string]$Prompt
    )
    $StartTime = Get-Date
    $Label = if ([string]::IsNullOrWhiteSpace($Id)) {$Provider } else { "$Id ($Provider)" }
    Write-Host "`n----------------------------------------"
    Write-Host "SLOT:     $Label"
    Write-Host "MODEL:    $Model"
    Write-Host "----------------------------------------"
    if ([string]::IsNullOrWhiteSpace($ApiKey)) {
        Write-Host "MISSING API KEY" -ForegroundColor Red
        return [PSCustomObject]@{
            Id       = $Id
            Provider = $Provider
            Model    = $Model
            Success  = $false
            Seconds  = $null
            Answer   = $null
            Raw      = $null
        }
    }
    $Uri = $null
    $Headers = $null
    $Body = $null
    $ProviderSupported = $false
    # --------------------------------------------------------
    # PREPARING GOOGLE REQUEST
    # --------------------------------------------------------
    if ($Provider -eq "Google") {
        $ProviderSupported = $true
        $Uri = $EndpointGoogle -f $Model
        $Headers = @{
            "x-goog-api-key" = $ApiKey
        }
        $Body = @{
            contents = @(
                @{
                    role = "user"
                    parts = @(
                        @{
                            text = $Prompt
                        }
                    )
                }
            )
        } | ConvertTo-Json -Depth 10
    }
    # --------------------------------------------------------
    # PREPARING GROQ REQUEST
    # --------------------------------------------------------
    if ($Provider -eq "Groq") {
        $ProviderSupported = $true
        $Uri = $EndpointGroqA
        $Headers = @{
            "Authorization" = "Bearer $ApiKey"
        }
        $Body = @{
            model = $Model
            messages = @(
                @{
                    role = "user"
                    content = $Prompt
                }
            )
        } | ConvertTo-Json -Depth 10
    }
    # --------------------------------------------------------
    # PREPARING REQUESTY REQUEST
    # --------------------------------------------------------
    if ($Provider -eq "Requesty") {
        $ProviderSupported = $true
        $Uri = $EndPointRequestyA
        $Headers = @{
            "Authorization" = "Bearer $ApiKey"
        }
        $Body = @{
            model = $Model
            messages = @(
                @{
                    role = "user"
                    content = $Prompt
                }
            )
        } | ConvertTo-Json -Depth 10
    }
    if (-not $ProviderSupported) {
        Write-Host "UNRECOGNIZED PROVIDER" -ForegroundColor Red
        return [PSCustomObject]@{
            Id       = $Id
            Provider = $Provider
            Model    = $Model
            Success  = $false
            Seconds  = $null
            Answer   = $null
            Raw      = $null
        }
    }
    $BodyBytes = [System.Text.Encoding]::UTF8.GetBytes($Body)
    # --------------------------------------------------------
    # SENDING REQUEST WITH RETRIES AND EXPLICIT UTF-8 DECODING
    # --------------------------------------------------------
    for ($Attempt = 0; $Attempt -le $MaxRetries; $Attempt++) {
        try {
            $WebResponse = Invoke-WebRequest -Uri $Uri -Method Post -Headers $Headers -ContentType "application/json; charset=utf-8" -Body $BodyBytes -TimeoutSec $TimeoutSec -UseBasicParsing -ErrorAction Stop
            $Reader = New-Object System.IO.StreamReader(
                $WebResponse.RawContentStream,
                [System.Text.Encoding]::UTF8
            )
            try {
                $JsonText = $Reader.ReadToEnd()
            }
            finally {
                $Reader.Close()
            }
            $Response = $JsonText | ConvertFrom-Json
            # RESPONSE EXTRACTION
            $Answer = $null
            if ($Provider -eq "Google") {
                $Answer = ($Response.candidates[0].content.parts |
                    ForEach-Object { $_.text }) -join "`n"
            }
            if ($Provider -eq "Groq") {
                $Answer =$Response.choices[0].message.content
            }
            if ($Provider -eq "Requesty") {
                $Answer =$Response.choices[0].message.content
            }

            $Elapsed = ((Get-Date) -$StartTime).TotalSeconds
            Write-Host "`nRESPONSE:" -ForegroundColor Green
            Write-Host $Answer
            Write-Host "`nTIME: $([math]::Round($Elapsed,2)) seconds" -ForegroundColor Cyan
            return [PSCustomObject]@{
                Id       = $Id
                Provider = $Provider
                Model    = $Model
                Success  = $true
                Seconds  = [math]::Round($Elapsed,2)
                Answer   = $Answer
                Raw      = $Response
            }
        }
        catch {
            $ErrMsg =$_.Exception.Message
            $StatusCode =$null
            $ResponseBody =$null
            if ($_.Exception.Response) {
                try {
                    $StatusCode = [int]$_.Exception.Response.StatusCode
                    $ErrStream =$_.Exception.Response.GetResponseStream()
                    if ($ErrStream) {
                        $Sr = New-Object System.IO.StreamReader($ErrStream, [System.Text.Encoding]::UTF8)
                        try {
                            $ResponseBody =$Sr.ReadToEnd()
                        }
                        finally {
                            $Sr.Close()
                        }
                    }
                }
                catch { }
            }
            Write-Host "`nATTEMPT ERROR $($Attempt + 1) [HTTP $StatusCode]" -ForegroundColor Red
            Write-Host "URI: $Uri" -ForegroundColor DarkGray
            Write-Host $ErrMsg
            if ($ResponseBody) {
                Write-Host "ERROR BODY: $ResponseBody" -ForegroundColor DarkYellow
            }
            if ($Attempt -lt $MaxRetries) {
                Start-Sleep -Seconds 2
            }
        }
    }
    Write-Host "`nREQUEST FAILED" -ForegroundColor Red
    return [PSCustomObject]@{
        Id       = $Id
        Provider = $Provider
        Model    = $Model
        Success  = $false
        Seconds  = $null
        Answer   = $null
        Raw      = $null
    }
}

# ============================================================
# HELPER FUNCTION: REVIEW JSON CLEANUP AND PARSING
# ============================================================
function ConvertFrom-ReviewJson {
    param([string]$Text)

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return $null
    }
    $Cleaned =$Text.Trim()
    $Cleaned =$Cleaned -replace '^```json\s*', '' -replace '^```\s*', '' -replace '\s*```$', ''
    $Cleaned = $Cleaned.Trim()

    try {
        return ($Cleaned | ConvertFrom-Json -ErrorAction Stop)
    }
    catch {
        if ($Cleaned -match '(?s)\{.*\}') {
            try {
                return ($Matches[0] | ConvertFrom-Json -ErrorAction Stop)
            }
            catch {
                return $null
            }
        }
        return $null
    }
}

# ============================================================
# STAGE 1: INITIAL RESPONSES FROM THE 4 COUNCIL MEMBERS
# ============================================================
Write-Host "`n==================== STAGE 1: COUNCIL MEMBERS ====================" -ForegroundColor Yellow
$ResultGoogle    = Invoke-AIProvider -Id "Google"    -Provider $ProviderGoogle    -ApiKey $ApiKeyGoogle   -Model $ModelGoogle    -Prompt $Prompt
$ResultGroqA     = Invoke-AIProvider -Id "GroqA"     -Provider $ProviderGroqA     -ApiKey $ApiKeyGroq     -Model $ModelGroqA     -Prompt $Prompt
$ResultRequestyA = Invoke-AIProvider -Id "RequestyA" -Provider $ProviderRequestyA -ApiKey $ApiKeyRequesty -Model $ModelRequestyA -Prompt $Prompt
$ResultRequestyB = Invoke-AIProvider -Id "RequestyB" -Provider $ProviderRequestyB -ApiKey $ApiKeyRequesty -Model $ModelRequestyB -Prompt $Prompt
$Counselors = @(
    @{ Id = "Google";    Provider = $ProviderGoogle;    ApiKey = $ApiKeyGoogle;   Model = $ModelGoogle;    Result = $ResultGoogle }
    @{ Id = "GroqA";     Provider = $ProviderGroqA;     ApiKey = $ApiKeyGroq;     Model = $ModelGroqA;     Result = $ResultGroqA }
    @{ Id = "RequestyA"; Provider = $ProviderRequestyA; ApiKey = $ApiKeyRequesty; Model = $ModelRequestyA; Result = $ResultRequestyA }
    @{ Id = "RequestyB"; Provider = $ProviderRequestyB; ApiKey = $ApiKeyRequesty; Model = $ModelRequestyB; Result = $ResultRequestyB }
)
$ValidCounselors = @($Counselors | Where-Object { $_.Result -and $_.Result.Success })
$ScoreBoard = @{}
foreach ($C in $ValidCounselors) {
    $ScoreBoard[$C.Id] = [PSCustomObject]@{
        Id         = $C.Id
        Provider   = $C.Provider
        Model      = $C.Model
        Answer     = $C.Result.Answer
        TotalScore = 0
        VotesCount = 0
        Notes      = New-Object System.Collections.Generic.List[string]
    }
}

# ============================================================
# STAGE 2: ANONYMOUS PEER REVIEW (SCORE 1-10)
# ============================================================
Write-Host "`n==================== STAGE 2: PEER REVIEW (1-10) ====================" -ForegroundColor Yellow
$ReviewResults = @()
foreach ($Reviewer in $ValidCounselors) {
    $Others = @($ValidCounselors | Where-Object { $_.Id -ne $Reviewer.Id })

    if ($Others.Count -eq 0) {
        continue
    }
    $LabelMap = @{}
    $OtherAnswersParts = @()
    $Index = 1
    foreach ($Other in $Others) {
        $RespLabel = "Answer $Index"
        $LabelMap[$RespLabel] = $Other.Id
        $OtherAnswersParts += "### $RespLabel`n$($Other.Result.Answer)"
        $Index++
    }
    $OtherAnswersBlock = $OtherAnswersParts -join "`n`n"

    $ReviewPrompt = @"
You are an impartial technical reviewer. You are given the original question and the anonymous responses from the other models in the council.
Do not mention provider or model names.

ORIGINAL QUESTION:
$Prompt

RESPONSES TO EVALUATE:
$OtherAnswersBlock

TASKS:
Assign each response an integer score from 1 to 10 based on accuracy, completeness, and clarity (1 = seriously incorrect/useless, 10 = excellent and comprehensive).

IMPORTANT: Respond EXCLUSIVELY in the following language:
$OutputLanguage

IMPORTANT: Respond EXCLUSIVELY with a valid JSON object, without any additional text or Markdown backticks, using exactly this structure:
{
  "valutazioni": [
    { "risposta": "Answer 1", "punteggio": 8, "motivazione": "Brief technical justification" },
    { "risposta": "Answer 2", "punteggio": 6, "motivazione": "Brief technical justification" },
    { "risposta": "Answer 3", "punteggio": 7, "motivazione": "Brief technical justification" }
  ]
}
"@

    $ReviewResult = Invoke-AIProvider `
        -Id "$($Reviewer.Id)-Review" `
        -Provider $Reviewer.Provider `
        -ApiKey $Reviewer.ApiKey `
        -Model $Reviewer.Model `
        -Prompt $ReviewPrompt

    $ReviewResults += $ReviewResult

    if ($ReviewResult.Success) {
        $Parsed = ConvertFrom-ReviewJson -Text $ReviewResult.Answer
        if ($null -ne $Parsed -and $null -ne $Parsed.valutazioni) {
            foreach ($Item in $Parsed.valutazioni) {
                $KeyLabel = "$($Item.risposta)".Trim()
                if ($LabelMap.ContainsKey($KeyLabel)) {
                    $TargetId = $LabelMap[$KeyLabel]
                    $ScoreVal = 0
                    if ([int]::TryParse("$($Item.punteggio)", [ref]$ScoreVal)) {
                        $ScoreVal = [math]::Max(1, [math]::Min(10, $ScoreVal))
                        $ScoreBoard[$TargetId].TotalScore += $ScoreVal
                        $ScoreBoard[$TargetId].VotesCount += 1
                        if (-not [string]::IsNullOrWhiteSpace($Item.motivazione)) {
                            $ScoreBoard[$TargetId].Notes.Add("($ScoreVal/10) $($Item.motivazione)")
                        }
                    }
                }
            }
        }
        else {
            Write-Host "WARNING: Invalid review JSON from $($Reviewer.Id); scores ignored." -ForegroundColor DarkYellow
        }
    }
}

# ============================================================
# RANKING IN DESCENDING SCORE ORDER
# ============================================================
$Ranking = @(
    $ScoreBoard.Values |
    ForEach-Object {
        $AverageScore = if ($_.VotesCount -gt 0) {
            [math]::Round($_.TotalScore / $_.VotesCount, 2)
        }
        else {
            0
        }
        $_ | Add-Member -NotePropertyName AverageScore -NotePropertyValue $AverageScore -PassThru
    } |
    Sort-Object -Property AverageScore, VotesCount -Descending
)
Write-Host "`n========================================"
Write-Host "COUNCIL MEMBER RANKING (DESCENDING ORDER)"
Write-Host "========================================"
$RankPos = 1
$RankingTable = foreach ($Entry in $Ranking) {
    $MaxPossible = $Entry.VotesCount * 10
    [PSCustomObject]@{
        Position   = $RankPos
        Id         = $Entry.Id
        Model      = $Entry.Model
        Average    = "$($Entry.AverageScore)/10"
        TotalScore = "$($Entry.TotalScore)/$MaxPossible"
        Votes      = $Entry.VotesCount
    }
    $RankPos++
}
$RankingTable | Format-Table -AutoSize
$AnonLetters = @("A", "B", "C", "D", "E")
$RankedBlocks = @()
for ($i = 0; $i -lt $Ranking.Count; $i++) {
    $Entry = $Ranking[$i]
    $Pos = $i + 1
    $Letter = if ($i -lt $AnonLetters.Count) { $AnonLetters[$i] } else { "$Pos" }
    $MaxPossible = $Entry.VotesCount * 10
    $NotesText = if ($Entry.Notes.Count -gt 0) {
        ($Entry.Notes | ForEach-Object { "- $_" }) -join "`n"
    }
    else {
        "- No reviewer comments available."
    }

    $RankedBlocks += @"
### Position $Pos - Council Member $Letter (Average score: $($Entry.AverageScore)/10; Total score: $($Entry.TotalScore)/$MaxPossible; Votes: $($Entry.VotesCount))
$($Entry.Answer)

Reviewer comments:
$NotesText
"@
}
$RankedAnswersBlock = $RankedBlocks -join "`n`n"

# ============================================================
# STAGE 3: CHAIRMAN (120B - GroqB)
# ============================================================
Write-Host "`n==================== STAGE 3: CHAIRMAN ====================" -ForegroundColor Yellow
$ChairmanPrompt = @"
Act as the Chairman of an AI model council.
You are provided with:
1. The original question.
2. The anonymous responses from the council members, ALREADY SORTED in descending order by their average peer-review score (each reviewer assigns a score from 1 to 10; a higher average indicates greater reliability and relevance). The total score and number of votes are provided as supplementary information.
3. The reviewers' brief justifications.

ORIGINAL QUESTION:
$Prompt

COUNCIL MEMBER RANKING AND RESPONSES:
$RankedAnswersBlock

TASKS:
Produce the best possible final answer, strictly following these weighting criteria:
- Base the core structure and conclusions on the responses at the top of the ranking (highest average scores).
- Incorporate details from lower-scoring responses only when they are useful, correct, and do not contradict the highest-scoring responses.
- Explicitly discard or correct any errors identified by the reviewers.
- Do not mention provider or model names.
- Include a brief final note summarizing the ranking received (Position, Average score, Total score, and number of votes) and explaining how it guided the synthesis.

IMPORTANT: Respond EXCLUSIVELY in the following language:
$OutputLanguage
"@
$ResultChairman = Invoke-AIProvider `
    -Id "Chairman-GroqB" `
    -Provider $ProviderGroqB `
    -ApiKey $ApiKeyGroq `
    -Model $ModelGroqB `
    -Prompt $ChairmanPrompt

# ============================================================
# EXECUTION SUMMARY
# ============================================================
Write-Host "`n========================================"
Write-Host "AI TEST SUMMARY (COUNCIL MEMBERS + CHAIRMAN)"
Write-Host "========================================"
@(
    $ResultGoogle,
    $ResultGroqA,
    $ResultRequestyA,
    $ResultRequestyB,
    $ResultChairman
) |
    Where-Object { $null -ne $_ } |
    Select-Object Id, Provider, Model, Success, Seconds |
    Format-Table -AutoSize

# ============================================================
# SAVE CHAIRMAN RESPONSE + RANKING TO .MD (80 CHARACTERS)
# ============================================================
if ($ResultChairman -and $ResultChairman.Success -and -not [string]::IsNullOrWhiteSpace($ResultChairman.Answer)) {
    Add-Type -AssemblyName System.Windows.Forms
    $SaveDialog = New-Object System.Windows.Forms.SaveFileDialog
    $SaveDialog.Title = "Save Chairman's final response"
    $SaveDialog.Filter = "Markdown (*.md)|*.md|All files (*.*)|*.*"
    $SaveDialog.DefaultExt = "md"
    $SaveDialog.AddExtension = $true
    $SaveDialog.FileName = "chairman_response.md"
    $SaveDialog.InitialDirectory = [Environment]::GetFolderPath("Desktop")
    if ($SaveDialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $MaxWidth = 80
        $Normalized = $ResultChairman.Answer -replace "`r`n", "`n" -replace "`r", "`n"
        $OutputLines = New-Object System.Collections.Generic.List[string]
        foreach ($Paragraph in ($Normalized -split "`n")) {
            if ([string]::IsNullOrWhiteSpace($Paragraph)) {
                $OutputLines.Add("")
                continue
            }
            $Words = $Paragraph.Trim() -split '\s+'
            $CurrentLine = ""
            foreach ($Word in $Words) {
                if ([string]::IsNullOrEmpty($CurrentLine)) {
                    $CurrentLine = $Word
                }
                elseif (($CurrentLine.Length + 1 + $Word.Length) -le $MaxWidth) {
                    $CurrentLine = "$CurrentLine $Word"
                }
                else {
                    $OutputLines.Add($CurrentLine)
                    $CurrentLine = $Word
                }
            }

            if (-not [string]::IsNullOrEmpty($CurrentLine)) {
                $OutputLines.Add($CurrentLine)
            }
        }
        # Append the ranking table to the end of the .md file
        $OutputLines.Add("")
        $OutputLines.Add("---")
        $OutputLines.Add("")
        $OutputLines.Add("## Council member ranking")
        $OutputLines.Add("")
        $OutputLines.Add("| Position | ID | Model | Average | Total Score | Votes |")
        $OutputLines.Add("| --- | --- | --- | --- | --- | --- |")
        if ($RankingTable -and $RankingTable.Count -gt 0) {
            foreach ($Row in $RankingTable) {
                $OutputLines.Add("| $($Row.Position) | $($Row.Id) | $($Row.Model) | $($Row.Average) | $($Row.TotalScore) | $($Row.Votes) |")
            }
        }
        else {
            $OutputLines.Add("| - | - | No data available | 0/10 | 0/0 | 0 |")
        }
        $Utf8Bom = New-Object System.Text.UTF8Encoding($true)
        [System.IO.File]::WriteAllLines($SaveDialog.FileName, $OutputLines, $Utf8Bom)
        Write-Host "Response and ranking saved to: $($SaveDialog.FileName)" -ForegroundColor Green
    }
    else {
        Write-Host "Save operation cancelled by the user." -ForegroundColor Yellow
    }
    $SaveDialog.Dispose()
}
else {
    Write-Host "No valid Chairman response available to save." -ForegroundColor DarkYellow
}
# END OF SCRIPT