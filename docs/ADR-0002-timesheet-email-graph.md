# ADR-0002: Enviar o timesheet pelo Microsoft Graph

- Status: Aceita
- Data: 2026-12-01

## Contexto

O usuário pediu o envio automático do timesheet para o RH e escolheu Microsoft
Graph. O MVP não tinha autenticação nem serviço remoto, e a conta Microsoft de
envio deve continuar sob controle do usuário.

## Decisão

O app pode enviar o XLSX atual somente depois de o usuário tocar em
**Enviar para RH**. O envio usa Microsoft Graph `POST /me/sendMail` com a
permissão delegada `Mail.Send`. O OAuth usa o fluxo de código de dispositivo:
no primeiro envio, o usuário autoriza a conta Microsoft no navegador; depois,
o app renova tokens e envia sem abrir o compositor de email. Nenhuma senha ou
segredo de cliente é armazenado no app. O Client ID público e o destinatário
padrão são configurados nas preferências locais; o refresh token fica no
armazenamento seguro do dispositivo.

O app não envia em segundo plano nem envia uma planilha diferente da exportação
atual revalidada. A planilha continua sujeita ao contrato XLSX e às validações
existentes. Não há backend. A integração requer que o usuário registre o app no
Microsoft Entra, habilite fluxo de cliente público e configure a permissão
delegada `Mail.Send`.

### Configuração do app pessoal

1. No [centro de administração do Microsoft Entra](https://entra.microsoft.com/),
   crie um registro chamado `OktaPonto`.
2. Em tipos de conta com suporte, escolha contas em qualquer diretório
   organizacional. O app usa a autoridade `/organizations`.
3. Em permissões de API, adicione Microsoft Graph > permissões delegadas >
   `Mail.Send`.
4. Em Autenticação > Configurações avançadas, habilite fluxos de cliente
   público. Não crie segredo de cliente.
5. Copie o Application (client) ID para Configurações no OktaPonto.
6. Toque em **Enviar para RH** e autorize o acesso no navegador da Microsoft.

O escopo permite enviar email como a conta conectada. O app não inicia envios
em segundo plano: cada mensagem depende do toque em **Enviar para RH**.

## Consequências

- O recurso depende de internet e de uma conta Microsoft com caixa postal e
  permissão para autorizar o app.
- O primeiro envio exige configuração do Client ID e consentimento da conta;
  a configuração não é incluída no APK.
- O app só confirma que o Graph aceitou a solicitação (`202 Accepted`), não a
  entrega final do email.
- Apagar os dados do app também apaga o destinatário, o Client ID e o token
  salvo.
- O usuário continua podendo compartilhar o XLSX pelo fluxo local existente.
