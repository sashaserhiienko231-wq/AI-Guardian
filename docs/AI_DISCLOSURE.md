# AI Disclosure

## Models and providers

- The application includes rule-based security analysis and a built-in guide with prepared
  answers. The guide is not generative AI, and the application says so.
- Generative answers come from Google Gemini (`gemini-helium` by default), Ollama, or OpenAI
  through an optional server and are marked.
- With a separate consent, Gemini explains suspicious messages. The risk itself comes from
  the rules.
- No cloud AI provider or API key is required.
- The URL model is a logistic regression on features of the address.

## Development disclosure

- Development tools: GitHub Copilot/Cursor Copilot SDK and VS Code; versions 2.1 and
  3.0 were made with Claude Code, including the texts of the lessons.
- AI-assisted contributions include initial project structure, backend endpoints, tests,
  Flutter interface code, and documentation.
- AI-generated code was reviewed and validated with automated tests and builds.
- Important project prompt: full-scale cross-platform AI Guardian specification supplied by
  the project owner.
- Upgrade 2.0 prompt included QR, ML, assistant, security, testing, and build requirements.
- No external dataset or model license is claimed until a real dataset is independently added.
- Version 2.0 local assistant, Ollama, and OpenAI provider integrations are implemented.
- OpenAI integration uses environment configuration and does not contain a stored API key.
- The verified training dataset is PhiUSIIL (UCI ID 967), licensed CC BY 4.0.
