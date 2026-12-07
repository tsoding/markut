# Unhardcode the video player

- STATUS: OPEN
- PRIORITY: 100
- TAGS:

We can introduce a func `player_cmd` and let the user define the video player cmd in `$HOME/.markut`:

```
"mpv"  player_cmd
"arg1" player_cmd
"arg2" player_cmd
...
```
