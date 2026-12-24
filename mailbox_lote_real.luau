-- PET SIMULATOR 99 / PROJECT REAL E EXECUTORES COMPATIVEIS
-- Edite somente LOTE_ID e PEDIDOS. Execute dentro do jogo.
-- Use um LOTE_ID novo a cada rodada. O executor grava o progresso deste lote.

local LOTE_ID = "rodada-005"
local PEDIDOS = [[
jullyegames 12m de gems
 
]]

-- Se faltar saldo, envia o maximo possivel depois de reservar a taxa.
local ENVIAR_PARCIAL = true
local INTERVALO_ENTRE_ENVIOS = 3

repeat task.wait() until game:IsLoaded()

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local Library = ReplicatedStorage:WaitForChild("Library")
local Network = require(Library.Client.Network)
local CurrencyCmds = require(Library.Client.CurrencyCmds)
local localPlayer = Players.LocalPlayer

local ambiente = type(getgenv) == "function" and getgenv() or _G
if ambiente.PS99MailboxRegistroIncerto then
	warn("Ha um envio confirmado sem registro salvo. Confira o historico do Mailbox antes de executar outro lote.")
	return
end
if ambiente.PS99MailboxFila and ambiente.PS99MailboxFila.rodando then
	warn("A fila do painel ainda esta enviando. Aguarde ela parar antes de executar este lote.")
	return
end
if ambiente.PS99MailboxLoteRodando then
	warn("Um lote ja esta em execucao nesta sessao.")
	return
end

local fatores = { k = 1e3, m = 1e6, b = 1e9, t = 1e12 }
local function interpretar(linha)
	linha = linha:gsub("^%s+", ""):gsub("%s+$", "")
	local nome, numero, sufixo, resto = linha:match("^([%w_]+)%s+(%d+)([kKmMbBtT]?)(.*)$")
	assert(nome, "Formato invalido: " .. linha)
	resto = resto:gsub("^%s+", ""):gsub("%s+$", ""):lower()
	assert(resto == "" or resto == "gems" or resto == "de gems", "Texto invalido: " .. linha)
	assert(#nome >= 3 and #nome <= 20, "Nick invalido: " .. nome)
	local gemas = tonumber(numero) * (fatores[sufixo:lower()] or 1)
	assert(gemas > 0 and gemas <= 9007199254740991, "Quantidade invalida: " .. linha)
	return { nome = nome, gemas = gemas }
end

local function lerPedidos()
	local pedidos = {}
	for linha in (PEDIDOS .. "\n"):gmatch("([^\n]*)\n") do
		linha = linha:gsub("^%s+", ""):gsub("%s+$", "")
		if linha ~= "" and not linha:match("^%-%-") then
			table.insert(pedidos, interpretar(linha))
		end
	end
	assert(#pedidos > 0, "O bloco PEDIDOS esta vazio. Remova -- do inicio das linhas que deseja enviar.")
	return pedidos
end

local function calcularTaxa()
	local Balancing = require(Library.Balancing)
	local Mailbox = require(Library.Types.Mailbox)
	local Save = require(Library.Client.Save)
	local fflagsScript = Library:FindFirstChild("FFlags", true)
	assert(fflagsScript and fflagsScript:IsA("ModuleScript"), "FFlags nao encontrado")
	local FFlags = require(fflagsScript)
	local multiplicador = tonumber(FFlags.Get(FFlags.Keys.DiamondSink_MailboxFee_Mult))
	local base = tonumber(Balancing.Constants.MailboxDiamondCost)
	local save = Save.Get()
	local envios = save and tonumber(save.MailboxSendsSinceReset)
	assert(multiplicador and base and envios, "Dados da taxa indisponiveis")
	return math.min(
		math.floor(math.floor(base * multiplicador) * math.pow(Mailbox.DiamondCostGrowthRate, envios)),
		math.floor(Mailbox.DiamondCostCap * multiplicador)
	)
end

local function enviar(nome, quantidade, item)
	for tentativa = 1, 4 do
		local chamadaOk, resposta, motivo = pcall(function()
			return Network.Invoke("EF_Relay", nome, "", item.Class.Name, item:GetUID(), quantidade)
		end)
		if not chamadaOk then return false, "Chamada incerta: " .. tostring(resposta) end
		if resposta then return true end
		local espera = type(motivo) == "string"
			and tonumber(motivo:match("^Please wait (%d+) seconds before doing that again"))
		if not espera or tentativa == 4 then
			return false, tostring(motivo or "Envio recusado pelo jogo")
		end
		print(string.format("Aguardando %d segundos antes de tentar novamente", espera + 1))
		task.wait(espera + 1)
	end
	return false, "Numero de tentativas esgotado"
end

local function executarLote()
	assert(LOTE_ID:match("^[%w_%-]+$"), "LOTE_ID deve conter apenas letras, numeros, _ ou -")
	assert(type(writefile) == "function" and type(readfile) == "function" and type(isfile) == "function",
		"Este script precisa das funcoes de arquivo do Project Real")
	local pedidos = lerPedidos()
	local partes = {}
	for _, pedido in ipairs(pedidos) do
		table.insert(partes, pedido.nome:lower() .. "|" .. string.format("%.0f", pedido.gemas))
	end
	local assinatura = table.concat(partes, "\n")
	if type(isfolder) == "function" and not isfolder("ps99_mail_lotes") then
		assert(type(makefolder) == "function", "O executor nao consegue criar a pasta de progresso")
		makefolder("ps99_mail_lotes")
	end
	local caminho = "ps99_mail_lotes/" .. LOTE_ID .. ".json"
	local function salvar(registro)
		local conteudo = HttpService:JSONEncode(registro)
		local ultimoErro
		for tentativa = 1, 3 do
			local ok, erro = pcall(writefile, caminho, conteudo)
			if ok then return end
			ultimoErro = erro
			task.wait(0.3)
		end
		error("Falha ao gravar o progresso: " .. tostring(ultimoErro))
	end
	local progresso
	if isfile(caminho) then
		progresso = HttpService:JSONDecode(readfile(caminho))
		assert(progresso.assinatura == assinatura,
			"Este LOTE_ID ja foi usado com outra lista. Altere LOTE_ID para uma nova rodada.")
	else
		progresso = { assinatura = assinatura, enviados = {} }
		for i = 1, #pedidos do progresso.enviados[i] = 0 end
		salvar(progresso)
	end

	print(string.format("Lote %s: %d pedido(s). Registro: %s", LOTE_ID, #pedidos, caminho))
	for i, pedido in ipairs(pedidos) do
		local jaEnviado = tonumber(progresso.enviados[i]) or 0
		assert(jaEnviado >= 0 and jaEnviado <= pedido.gemas, "Registro invalido no pedido " .. i)
		local restante = pedido.gemas - jaEnviado
		if restante > 0 then
			local nomeOk, userId = pcall(Players.GetUserIdFromNameAsync, Players, pedido.nome)
			if not nomeOk or type(userId) ~= "number" then
				warn("Lote parado: nick nao encontrado: " .. pedido.nome)
				return
			end
			local item = CurrencyCmds.GetItem("Diamonds")
			if not item then warn("Lote parado: gemas nao encontradas no inventario"); return end
			local saldoOk, saldo = pcall(function() return item:GetAmount() end)
			if not saldoOk or type(saldo) ~= "number" then
				warn("Lote parado: nao foi possivel consultar o saldo")
				return
			end
			local taxaOk, taxa = pcall(calcularTaxa)
			if not taxaOk or type(taxa) ~= "number" then
				warn("Lote parado: nao foi possivel calcular a taxa: " .. tostring(taxa))
				return
			end
			local disponivel = math.floor(saldo - taxa)
			local quantidade = ENVIAR_PARCIAL and math.min(restante, disponivel) or restante
			if quantidade <= 0 or quantidade > disponivel then
				warn(string.format("Lote parado em %s: saldo %.0f, taxa %.0f, faltam %.0f", pedido.nome, saldo, taxa, restante))
				return
			end
			local ok, motivo = enviar(pedido.nome, quantidade, item)
			if not ok then
				warn(string.format("Lote parado em %s: %s", pedido.nome, motivo))
				return
			end
			progresso.enviados[i] = jaEnviado + quantidade
			local gravou, erroGravacao = pcall(salvar, progresso)
			if not gravou then
				ambiente.PS99MailboxRegistroIncerto = { lote = LOTE_ID, indice = i, nome = pedido.nome, quantidade = quantidade }
				error("Envio confirmado, mas o registro nao foi salvo: " .. tostring(erroGravacao))
			end
			print(string.format("CONFIRMADO %d/%d: %s recebeu %.0f gems; faltam %.0f", i, #pedidos,
				pedido.nome, quantidade, pedido.gemas - progresso.enviados[i]))
			if progresso.enviados[i] < pedido.gemas then
				print("Lote pausado apos envio parcial. Execute novamente quando houver mais gemas.")
				return
			end
			task.wait(INTERVALO_ENTRE_ENVIOS)
		else
			print(string.format("JA ENVIADO %d/%d: %s", i, #pedidos, pedido.nome))
		end
	end
	print("Lote concluido. Todos os pedidos foram enviados. Para uma nova rodada, altere LOTE_ID (ex.: rodada-002).")
end

ambiente.PS99MailboxLoteRodando = true
task.spawn(function()
	local ok, erro = pcall(executarLote)
	ambiente.PS99MailboxLoteRodando = false
	if not ok then warn("Lote interrompido: " .. tostring(erro)) end
end)
