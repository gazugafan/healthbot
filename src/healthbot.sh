#!/usr/bin/env bash

#############
# HealthBot #
#-----------################################
# Ridiculously simple server health alerts #
# https://github.com/gazugafan/healthbot   #
############################################

#HealthBot starts by running all .enabled files in this folder to load general configuration or do any other bootstrapping.
#Next, HealthBot runs all .enabled files in the /checks subfolder to check for health problems--adding any problems it finds to a health_problems array.
#Finally, if any problems are found (and alert throttling isn't in effect), HealthBot will run all .enabled files in the /alerts subfolder to alert you of the problems in various ways.

#Configuration for each check and alert is contained right in their respective file.


#path to configuration folder. this folder should contain general configuration files, along with the "checks" and "alerts" subfolders
configuration_path=/etc/healthbot

#path where HealthBot will store a few state files to track alert throttling and consecutive problem counts. there should be no reason to change this.
#this must be a folder only root can write to (never somewhere like /tmp). HealthBot refuses to run if anyone else could write to it.
state_dir=/var/lib/healthbot















#############################
# HACKERS MAY PROCEED BELOW #
#############################

#create the state folder so only root can use it, and refuse to run if anyone else could have tampered with it
umask 077
if [ ! -e "$state_dir" ]; then
    mkdir -m 700 "$state_dir" || exit 1
fi
if [ -L "$state_dir" ] || [ ! -d "$state_dir" ] || [ "$(stat -c %u "$state_dir")" != "0" ] || [ $(( 0$(stat -c %a "$state_dir") & 022 )) -ne 0 ]; then
    echo "HealthBot: $state_dir must be a folder owned by root that only root can write to" >&2
    exit 1
fi

#reads a counter file, treating anything that isn't a plain number as 0
read_count () {
    local count
    count=$(cat "$1" 2>/dev/null)
    [[ "$count" =~ ^[0-9]{1,9}$ ]] || count=0
    echo "$count"
}

#default general settings (can be overridden in general.enabled)
throttle_alerts=no
global_consecutive_threshold=1

#include general configuration
for f in $configuration_path/*.enabled; do source "$f"; done

#path to stamp file for alert throttling. should be no reason to change
stamp_file="$state_dir/alert_throttle_stamp"

#we'll store all health problems in this array
health_problems=()

#include all checks
for f in $configuration_path/checks/*.enabled; do
    #reset the check's consecutive threshold to 1 before loading
    check_consecutive_threshold=1

    #record how many problems we had before running this check
    pre_count=${#health_problems[@]}

    source "$f"

    #check how many problems we have after running the check
    post_count=${#health_problems[@]}

    check_name=$(basename "$f")
    check_count_file="$state_dir/${check_name}.count"

    if [ "$post_count" -gt "$pre_count" ]; then
        #the check found a problem. increment its consecutive counter...
        check_count=$(read_count "$check_count_file")
        check_count=$((10#$check_count + 1))
        echo "$check_count" > "$check_count_file"

        #if the check hasn't failed consecutively enough times, remove the newly added problems from the array for this run...
        if [ "$check_count" -lt "$check_consecutive_threshold" ]; then
            health_problems=("${health_problems[@]:0:$pre_count}")
        fi
    else
        #the check did not find any problems, reset its counter...
        rm -f "$check_count_file"
    fi
done

#used to send all enabled alerts
send_alerts () {
    for f in $configuration_path/alerts/*.enabled; do source "$f"; done
}

#if there are any problems, we may want to send alerts
problems_count=${#health_problems[@]}
global_count_file="$state_dir/global.count"

if [ "$problems_count" -gt 0 ]; then

    #increment global consecutive problems counter
    global_count=$(read_count "$global_count_file")
    global_count=$((10#$global_count + 1))
    echo "$global_count" > "$global_count_file"

    #only evaluate alerts if the global consecutive threshold is met
    if [ "$global_count" -ge "$global_consecutive_threshold" ]; then

        #if throttling passes, send alerts
        if [ "$throttle_alerts" = "no" ]; then
            send_alerts
        elif [ "$throttle_alerts" = "first" ]; then
            if [ ! -f "$stamp_file" ]; then
                touch -d '1 June 2010 12:00' "$stamp_file"
                send_alerts
            fi
        else
            [ ! -f "$stamp_file" ] && touch -d '1 June 2010 12:00' "$stamp_file" #create stamp file if we haven't yet
            cur_time=$(date +%s)
            stamp_time=$(stat "$stamp_file" -c %Y)
            time_diff=$(expr $cur_time - $stamp_time)
            if [ "$time_diff" -gt "$throttle_alerts" ]; then
                touch "$stamp_file"
                send_alerts
            fi
        fi
    fi
else
    #if problems have cleared, clear the global count and the throttle stamp file
    rm -f "$global_count_file"
	rm -f "$stamp_file"
fi
