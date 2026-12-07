#!/bin/sh
/usr/sbin/klp keep
/usr/sbin/klp restore
exec /usr/sbin/klp apply
