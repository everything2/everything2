import React from 'react'

import './EditorHideWriteup.css'
import { FaEye,FaEyeSlash } from "react-icons/fa"
import { IconContext } from "react-icons"
import { pressable } from '../utils/pressable'

const EditorHideWriteup = ({entry,editorHideWriteupChange}) => {
  return <IconContext.Provider value={{style: { lineHeight: "inherit!important", verticalAlign: "middle" }}}>
      &nbsp;<span className="editorhidelink" aria-label="Toggle writeup visibility" {...pressable(() => editorHideWriteupChange(entry.node_id,!entry.notnew))}>{(entry.notnew)?(<>{'('}<FaEyeSlash />{')'}</>):(<>{'('}<FaEye />{')'}</>)}</span></IconContext.Provider>
}

export default EditorHideWriteup
