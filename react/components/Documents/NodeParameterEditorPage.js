import React from 'react'
import NodeParameterEditor from './NodeParameterEditor'
import { urlParams } from '../../utils/urlParams'
import { usePageData } from '../../hooks/usePageData'
import Loading from '../Loading'

const NO_NODE = 'No node to check the parameters for. Use this from the C_E tools menu in Master Control.'

/**
 * NodeParameterEditorPage - opens NodeParameterEditor on the node in ?for_node=
 */
const NodeParameterEditorPage = () => {
  const forNode = urlParams().text('for_node')
  const known = /^\d+$/.test(forNode)
  const { data, error } = usePageData(known ? '/api/node_parameter' : null, { node_id: forNode })

  if (!known) return <NodeParameterEditor data={{ no_node: 1, message: NO_NODE }} />
  if (error) return <NodeParameterEditor data={{ error }} />
  if (!data) return <div className="node-parameter-editor"><Loading /></div>

  return (
    <NodeParameterEditor
      data={{
        target_node: data.node,
        available_params: data.available_parameters,
        current_params: data.current_parameters
      }}
    />
  )
}

export default NodeParameterEditorPage
