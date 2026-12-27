\# PS Council AI



\#### (by ScRiGe.IT)



\# PS Council AI



\#### (by ScRiGe.IT)



!\[PowerShell](https://img.shields.io/badge/PowerShell-5.1-blue?logo=powershell\&logoColor=white)

!\[Platform](https://img.shields.io/badge/platform-Windows-0078D6?logo=windows\&logoColor=white)

!\[License](https://img.shields.io/badge/license-MIT-green.svg)

!\[AI](https://img.shields.io/badge/AI-multi--model-purple)

!\[Status](https://img.shields.io/badge/status-testing-orange)

!\[Version](https://img.shields.io/badge/version-beta1-blue)



!\[PS Council AI](PSCouncilAI\_image.png)



PS Council AI is a PowerShell 5.1 script that brings together multiple language models from different providers to produce a shared answer through a process of comparison, peer review, and final synthesis.



The project follows the general approach of Andrej Karpathy's LLM Council, but it is an independent implementation written from scratch in PowerShell. It is neither a direct port nor a refactoring of the original code.



\## How it works



The workflow is organized into three stages.



\## 1. Council responses



The script sends the same prompt to four AI models configured across three providers:



| Slot | Provider | Configured model |

| --- | --- | --- |

| Google | Google AI | `gemini-3.5-flash-lite` |

| GroqA | Groq | `qwen/qwen3.8-27b` |

| RequestyA | Requesty | `nvidia/nemotron-3.5-lightning-30b-a3b` |

| RequestyB | Requesty | `google/gemma-4-31b-it` |



Each model generates an independent response. Valid responses are collected and passed to the next stage.



\## 2. Anonymous peer review



Each council member evaluates the other members' responses without being given the names of the associated providers or models.



The evaluation considers:



\- Accuracy

\- Completeness

\- Clarity



Each response receives an integer score from 1 to 10, accompanied by a brief technical explanation.



Reviewers must return their evaluations in JSON format. The script cleans and parses the returned data, validates it, and aggregates the scores.



Once the reviews are complete, the script builds a ranking in descending order of average score. Total scores and vote counts are also retained. Reviewers' comments are passed to the Chairman.



\## 3. Chairman synthesis



The responses are presented to the Chairman in ranking order, together with the reviewers' comments.



The Chairman uses the `openai/gpt-oss-120b` model through Groq. Its task is to produce a final answer that:



\- Uses the highest-ranked responses as its main foundation.

\- Incorporates useful and consistent elements from other responses where appropriate.

\- Takes into account errors highlighted by the reviewers.

\- Does not disclose provider or model names.

\- Ends with a brief note about the ranking results and their role in the synthesis.



The ranking is not a substitute for fact-checking. It represents the outcome of the models' comparison and serves as a guide for the final synthesis.



\## Interface and output



The script uses a Windows Forms window for prompt entry:



\- `Enter`: inserts a new line.

\- `Ctrl + Enter`: submits the prompt and starts processing.

\- `Esc`: cancels the operation.



During execution, the console displays the models being queried, their responses, execution times, and any HTTP errors.



If the Chairman produces a valid response, a dialog box allows you to save it as a Markdown (`.md`) file. The document contains the final answer followed by the council members' ranking table.



The exported file uses UTF-8 with BOM encoding and applies an 80-character word wrap to the response text.



\## Requirements



\- Windows.

\- Windows PowerShell 5.1 (the script uses Windows Forms and .NET Framework components).

\- Internet connection.

\- Valid API keys for the providers in use:

&#x20; - \[Google AI Studio](https://aistudio.google.com/api-keys)

&#x20; - \[Groq Console](https://console.groq.com/keys)

&#x20; - \[Requesty](https://app.requesty.ai/)



The models listed above are the ones configured in the reference script. Model availability, identifiers, free-tier quotas, usage limits, and provider terms may change over time.



\## 4. Configuration



PS Council AI reads its configuration from a `.env` file located in the same directory as the PowerShell script.



1\. Clone or download the repository.

2\. Copy `.env.example` and rename the copy to `.env`.

3\. Open `.env` in a text editor.

4\. Insert your API keys and configure the desired settings.

5\. Save the file.

6\. Run the PowerShell script.



Example configuration:



```ini

\\# API KEYS

ApiKeyGoogle=YOUR\\\_GOOGLE\\\_API\\\_KEY

ApiKeyGroq=YOUR\\\_GROQ\\\_API\\\_KEY

ApiKeyRequesty=YOUR\\\_REQUESTY\\\_API\\\_KEY



\\# GENERAL CONFIGURATION

OutputLanguage=English

TimeoutSec=240

MaxRetries=1

```



Available configuration parameters:



| Parameter | Description |

| --- | --- |

| `ApiKeyGoogle` | Google AI Studio API key |

| `ApiKeyGroq` | Groq API key |

| `ApiKeyRequesty` | Requesty API key |

| `OutputLanguage` | Language used for the generated output |

| `TimeoutSec` | HTTP request timeout in seconds |

| `MaxRetries` | Maximum number of retry attempts |



Check that the configured model identifiers and endpoints are still available from their respective providers.



\*\*Security:\*\* Never publish your `.env` file or share your API keys. The `.env` file is excluded from Git through `.gitignore`. Only `.env.example`, containing placeholder values, should be included in the repository.



\## Running the script



Open a Windows PowerShell 5.1 window in the project directory and run:



```powershell

.\\\\PSCouncilAI.ps1

```



If Windows blocks script execution because of the local execution policy, review your PowerShell execution policy settings and apply a configuration appropriate for your environment. Avoid changing the machine-wide policy without first considering the implications.



\## Technical details



\- Implemented as a single PowerShell script.

\- REST HTTP calls to providers, with no dedicated AI SDK dependencies.

\- TLS 1.2 support.

\- Explicit UTF-8 encoding for requests and responses.

\- Configurable request timeout.

\- Configurable retry attempts.

\- HTTP error diagnostics, displaying the status code and response body when available.

\- Parsing and validation of peer-review JSON responses.

\- Failed model responses are excluded from the set of valid council members.

\- Requests are executed sequentially.



Total processing time therefore depends on the number of calls, provider response times, and any additional retry attempts.



\## Limitations and considerations



PS Council AI is an experimental, demonstrative project. Output quality depends on the selected models, their respective services, the quality of their responses, and their ability to follow the JSON format required during peer review.



The review is anonymous with respect to the models' declared identities, but it is not an independent evaluation or a guarantee of correctness. Models may share the same errors, produce inconsistent judgments, or assign scores influenced by response style.



API keys, as well as any usage costs or limits, remain the user's responsibility. Always verify generated information independently before using the system to make important decisions.



\## Reference and inspiration



This project draws inspiration from the architectural approach of Andrej Karpathy's LLM Council.



PS Council AI is an independent PowerShell 5.1 implementation, developed from scratch and adapted to a workflow based on APIs from different providers.



\## Info \& Contacts



If you like this project, please give it a star!



Have any questions or suggestions for improvement? Send a request to info@scrige.it.



\## License



This project is distributed under the MIT License. See the `LICENSE` file for the full license text.



The license applies to the code in this repository. Third-party services, models, and APIs remain subject to their own licenses and terms of use.

