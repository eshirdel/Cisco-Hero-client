use scripting additions

on run argv
    set actionName to item 1 of argv
    if actionName is "start" then
        set passwordPipe to item 2 of argv
        set clientPath to item 3 of argv
        if clientPath is not "/opt/homebrew/bin/openconnect" and clientPath is not "/usr/local/bin/openconnect" then error "Unsupported OpenConnect path."
        set commandLine to quoted form of clientPath
        repeat with argumentIndex from 4 to count of argv
            set commandLine to commandLine & " " & quoted form of (item argumentIndex of argv)
        end repeat
        set commandLine to commandLine & " < " & quoted form of passwordPipe
        set outputText to do shell script commandLine with administrator privileges with prompt "Company VPN needs administrator access to start the tunnel and update your network routes."
        return outputText
    else if actionName is "stop" then
        set vpnPID to item 2 of argv
        set vpnPIDFile to item 3 of argv
        set guardCommand to "pid=" & quoted form of vpnPID & "; file=" & quoted form of vpnPIDFile & "; "
        set guardCommand to guardCommand & "case \"$pid\" in ''|*[!0-9]*) exit 1;; esac; [ \"$pid\" -gt 1 ] || exit 1; "
        set guardCommand to guardCommand & "[ \"$(/bin/cat \"$file\" 2>/dev/null)\" = \"$pid\" ] || exit 0; "
        set guardCommand to guardCommand & "case \"$(/bin/ps -p \"$pid\" -o comm=)\" in */openconnect|openconnect) ;; *) exit 0;; esac; "
        set guardCommand to guardCommand & "case \" $(/bin/ps -p \"$pid\" -o args=) \" in *\" --pid-file=$file \"*) /bin/kill -TERM \"$pid\";; esac"
        set outputText to do shell script guardCommand with administrator privileges with prompt "Company VPN needs administrator access to stop the tunnel and restore your network routes."
        return outputText
    end if
    error "Unknown Company VPN administrator action."
end run
