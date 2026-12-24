-- PET SIMULATOR 99 / PROJECT REAL E EXECUTORES COMPATIVEIS
-- Edite PEDIDOS. Cada execucao tenta enviar todos os pedidos novamente.

local PEDIDOS = [[
MonarkyBr 100b de gems
]]

-- Se faltar saldo, envia o maximo possivel depois de reservar a taxa.
local ENVIAR_PARCIAL = true
local INTERVALO_ENTRE_ENVIOS = 3

repeat task.wait() until game:IsLoaded()

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Library = ReplicatedStorage:WaitForChild("Library")
local Network = require(Library.Client.Network)
local CurrencyCmds = require(Library.Client.CurrencyCmds)

local ambiente = type(getgenv) == "function" and getgenv() or _G
if ambiente.PS99MailboxRodando then
	warn("Um envio ja esta em andamento nesta sessao.")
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
	assert(#pedidos > 0, "O bloco PEDIDOS esta vazio")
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

local function executar()
	local pedidos = lerPedidos()
	print(string.format("Iniciando %d pedido(s). Esta execucao nao usa registro de rodadas.", #pedidos))
	for i, pedido in ipairs(pedidos) do
		local nomeOk, userId = pcall(Players.GetUserIdFromNameAsync, Players, pedido.nome)
		if not nomeOk or type(userId) ~= "number" then
			warn("Fila parada: nick nao encontrado: " .. pedido.nome)
			return
		end
		local item = CurrencyCmds.GetItem("Diamonds")
		if not item then warn("Fila parada: gemas nao encontradas no inventario"); return end
		local saldoOk, saldo = pcall(function() return item:GetAmount() end)
		if not saldoOk or type(saldo) ~= "number" then
			warn("Fila parada: nao foi possivel consultar o saldo")
			return
		end
		local taxaOk, taxa = pcall(calcularTaxa)
		if not taxaOk or type(taxa) ~= "number" then
			warn("Fila parada: nao foi possivel calcular a taxa: " .. tostring(taxa))
			return
		end
		local disponivel = math.floor(saldo - taxa)
		local quantidade = ENVIAR_PARCIAL and math.min(pedido.gemas, disponivel) or pedido.gemas
		if quantidade <= 0 or quantidade > disponivel then
			warn(string.format("Fila parada em %s: saldo %.0f, taxa %.0f, pedido %.0f", pedido.nome, saldo, taxa, pedido.gemas))
			return
		end
		local ok, motivo = enviar(pedido.nome, quantidade, item)
		if not ok then
			warn(string.format("Fila parada em %s: %s", pedido.nome, motivo))
			return
		end
		print(string.format("CONFIRMADO %d/%d: %s recebeu %.0f gems; faltaram %.0f neste pedido", i, #pedidos,
			pedido.nome, quantidade, pedido.gemas - quantidade))
		if quantidade < pedido.gemas then
			print("Fila parada apos envio parcial. A proxima execucao comecara a lista do inicio.")
			return
		end
		if i < #pedidos then task.wait(INTERVALO_ENTRE_ENVIOS) end
	end
	print("Fila concluida. Nova execucao enviara os pedidos novamente.")
end

ambiente.PS99MailboxRodando = true
task.spawn(function()
	local ok, erro = pcall(executar)
	ambiente.PS99MailboxRodando = false
	if not ok then warn("Fila interrompida: " .. tostring(erro)) end
end)
