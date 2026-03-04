# Gerenciador global do jogo.

# Aqui vai ser gerenciado os estados do jogo e manter referência
# ao jogador.

extends Node

# --- Sinais

## Sinal emitido quando player é registrado.
signal player_registered(player: Node3D);

## Sinal emitido quando o jogo é pausado.
signal game_paused(is_paused: bool);

# --- Estados do jogo

enum GameState {
	MENU,
	PLAYING,
	PAUSED,
	LOADING,
	GAME_OVER,
}

var current_state: GameState = GameState.MENU;

var is_paused: bool = false:
	set(value):
		is_paused = value;
		get_tree().paused = value;
		game_paused.emit(value);
	
# --- Referências Globais.

## Referência ao player.
var player: Node3D = null:
	set(value):
		player = value;
		if (player):
			player_registered.emit(player);

func _ready() -> void:
	# Configura para não travar nesse node.
	process_mode = Node.PROCESS_MODE_ALWAYS;
	
func _input(event: InputEvent) -> void:
	# Pausar o jogo.
	if(event.is_action_pressed("Pause")):
		toogle_pause();
		

# --- Funções Públicas
## Registra Player no sistema,
func register_player(p: Node3D) -> void:
	player = p;

## Remove ref.
func unregister_player() -> void:
	player = null;
	
## Alterna entre pausado/despausado.
func toogle_pause() -> void:
	is_paused = !is_paused;
	## Debug.
	print("Jogo está pausado!");
	

## Muda o estado do jogo.
func change_state(new_state: GameState) -> void:
	current_state = new_state;
	## Debug.
	print("Estado atual: %d" % current_state);
	
## Retorna se está em jogo.
func is_playing() -> bool:
	return current_state == GameState.PLAYING and not is_paused;
	
## Debug.
func debug_info() -> void:
	print("=== GAME MANAGER DEBUG ===")
	print("Estado: %s" % GameState.keys()[current_state])
	print("Pausado: %s" % is_paused)
	print("Player: %s" % ("Registrado" if player else "Não registrado"))
	print("==========================")
